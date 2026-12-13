{
  description = "cl-nix-forge -- crane for Common Lisp/ASDF: a Nix flake-library for building, testing, and composing ASDF systems as Nix derivations.";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    orgsite.url = "github:nerima-lisp/orgsite/bfc0956dc407a614421acb4210c65d7942efebdd";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      treefmt-nix,
      orgsite,
      ...
    }:
    let
      # x86_64-linux is what CI gates; aarch64-darwin is the development
      # machine. Every per-system output -- packages, checks, apps AND devShells
      # -- comes from this one list, so leaving aarch64-darwin out takes `nix
      # build` and `nix develop` off the development machine as well. That trade
      # was made on 2026-08-01 and reverted on 2026-08-02; aarch64-darwin carries
      # no CI gate, which PACKAGE_STANDARD.md's "systems" section accepts
      # explicitly. aarch64-linux and x86_64-darwin are nobody's verification and
      # are not declared.
      systems = [
        "x86_64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;

      pkgsFor = system: import nixpkgs { inherit system; };

      clFor =
        system:
        import ./lib/default.nix {
          inherit (pkgsFor system) lib;
          pkgs = pkgsFor system;
        };

      # Each entry contributes `packages`/`checks`/`devShells`. Almost all of
      # them are examples, which double as this library's test suite; `docs`
      # is not an example but has the same shape, so this
      # repository's own documentation site is built by this repository's own
      # `mkOrgsiteDocs` and is gated by the same duplicate-name guard.
      contributorsFor =
        system:
        let
          pkgs = pkgsFor system;
          cl = clFor system;
          call =
            path:
            import path (
              {
                inherit cl pkgs;
                inherit (pkgs) lib;
              }
              // pkgs.lib.optionalAttrs (builtins.elem path [
                ./docs
                ./examples/flake-outputs
                ./examples/org-preset
                ./examples/simple-library
              ]) { inherit orgsite; }
            );
        in
        {
          docs = call ./docs;
          simple-library = call ./examples/simple-library;
          multi-system-repo = call ./examples/multi-system-repo;
          native-library-consumer = call ./examples/native-library-consumer;
          multi-lisp-matrix = call ./examples/multi-lisp-matrix;
          asd-search-path = call ./examples/asd-search-path;
          check-only-dependencies = call ./examples/check-only-dependencies;
          checks-and-coverage = call ./examples/checks-and-coverage;
          flake-outputs = call ./examples/flake-outputs;
          org-preset = call ./examples/org-preset;
        };

      # Reject duplicate names rather than allowing a later contributor to
      # shadow an earlier one silently.
      mergeAttr =
        attrName: contributors:
        nixpkgs.lib.foldl' (
          acc: contributorName:
          let
            contribution = contributors.${contributorName}.${attrName} or { };
            duplicateNames = nixpkgs.lib.intersectLists (builtins.attrNames acc) (
              builtins.attrNames contribution
            );
          in
          assert nixpkgs.lib.assertMsg (duplicateNames == [ ])
            "flake.nix: duplicate ${attrName} entries from ${contributorName}: ${nixpkgs.lib.concatStringsSep ", " duplicateNames}";
          acc // contribution
        ) { } (builtins.attrNames contributors);

      treefmtEval = forAllSystems (system: treefmt-nix.lib.evalModule (pkgsFor system) ./treefmt.nix);

      versionExtractorContract =
        system:
        let
          pkgs = pkgsFor system;
          results = import ./lib/batteries/version.test.nix { inherit (pkgs) lib; };
        in
        assert pkgs.lib.all (result: result) (builtins.attrValues results);
        pkgs.runCommand "version-extractor-contract" { } "touch $out";

      staticCheckerContract =
        system:
        let
          pkgs = pkgsFor system;
          checkRuntime = import ./lib/core/check-runtime.nix {
            inherit pkgs;
            lib = pkgs.lib;
          };
        in
        pkgs.runCommand "static-checker-contract"
          {
            nativeBuildInputs = checkRuntime.packages ++ [ pkgs.sbcl ];
          }
          ''
            ${checkRuntime.isolateHome}
            ${checkRuntime.withTimeLimit {
              label = "static-checker-contract";
              command = nixpkgs.lib.escapeShellArgs [
                "${pkgs.sbcl}/bin/sbcl"
                "--script"
                "${./.}/lib/checks/tests.lisp"
              ];
            }}
            touch "$out"
          '';

      # docs/src/reference/api.org and lib/default.nix are supposed to name the
      # same attributes. Until this check nothing held them to it, and the gap
      # was not theoretical: `mkPackageFlake` was exported in v0.3.0 and
      # referred to by name on three pages while having no row in the index
      # until v0.4.1, and `asdSystemDependencies` repeated the failure exactly.
      #
      # A substring search per attribute, not a table parse. An Org parser
      # would be a second thing to keep correct, and the failure it would buy
      # -- a row filed under the wrong group -- is not the failure that has
      # happened twice.
      #
      # The needle is the linked Org description, not a bare name,
      # because a bare mention is exactly what `mkPackageFlake` already had:
      # matching prose would have called that state documented. Every row in
      # the index links its function to the entry on its group's page, so the
      # linked form is what "has a row" means here. `orgsite build`
      # (checks.docs) then rejects a row whose anchor does not resolve, which
      # is the other half of the invariant.
      #
      # One direction only. An index row for an attribute `lib/default.nix`
      # no longer exports is a stale row, not an undocumented function, and it
      # is not what this check exists to prevent.
      apiIndexContract =
        system:
        let
          pkgs = pkgsFor system;
          index = builtins.readFile ./docs/src/reference/api.org;
          undocumented = builtins.filter (name: !(pkgs.lib.hasInfix "][=${name}=]]" index)) (
            builtins.attrNames (clFor system)
          );
        in
        assert pkgs.lib.assertMsg (undocumented == [ ])
          "flake.nix: docs/src/reference/api.org has no row for ${nixpkgs.lib.concatStringsSep ", " undocumented} -- exported by lib/default.nix, so the API index is incomplete";
        pkgs.runCommand "api-index-contract" { } "touch $out";
    in
    {
      lib = forAllSystems clFor;

      packages = forAllSystems (system: mergeAttr "packages" (contributorsFor system));

      devShells = forAllSystems (system: mergeAttr "devShells" (contributorsFor system));

      formatter = forAllSystems (system: treefmtEval.${system}.config.build.wrapper);

      checks = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
          cl = clFor system;
          contributors = contributorsFor system;
          featureLintBuilderContract = cl.mkFeatureLintCheck {
            src = ./lib/checks/fixtures/feature-lint/valid;
            featureDefinitions = "nix/feature-dependencies.sexp";
            glossary = "docs/glossary.md";
            glossaryHeadingPrefix = "## ";
            exportSurface = "t/export-surface.txt";
            mode = "strict";
            legacyInternalRefs = "t/legacy-internal-refs.sexp";
            forbiddenNames = [
              "phases"
              "misc"
              "utils"
              "helpers"
            ];
            numberedPrefixes = [
              "FR-"
              "W"
            ];
            packagePrefix = "fixture/valid/";
            infraSuffix = "/infra";
          };
          orphanTestsBuilderContract = cl.mkOrphanTestCheck {
            src = ./lib/checks/fixtures/orphan-tests/multi-system-nested;
            testRoots = [ "t" ];
            testSystems = [
              "forge-tests/alpha"
              "forge-tests/beta"
            ];
          };

          # This repository's own test suite. `contributorsFor` says the
          # examples double as it: `examples/*/default.nix` drive `mkPackage`,
          # `mkTestCheck`, `mkCoverageReport`, `mkPackageFlake` and the org
          # preset against real ASDF trees, several of them by asserting that a
          # broken input *fails*. `version-extractor-contract`
          # covers the one piece of pure evaluation no example can reach, since
          # `fromAsdSystem` parses a string and never builds anything.
          # `api-index-contract` covers the other: whether the API index still
          # names everything `lib/default.nix` exports is a fact about two
          # files, which no example built from a source tree can observe.
          suite = (mergeAttr "checks" contributors) // {
            dedup-order-contract =
              assert import ./lib/checks/dedup-order.nix { inherit (pkgs) lib; };
              pkgs.runCommand "dedup-order-contract" { } "touch $out";
            version-extractor-contract = versionExtractorContract system;
            api-index-contract = apiIndexContract system;
            static-checker-contract = staticCheckerContract system;
            feature-lint-builder-contract = featureLintBuilderContract;
            orphan-tests-builder-contract = orphanTestsBuilderContract;
          };
        in
        suite
        // {
          formatting = treefmtEval.${system}.config.build.check self;

          # `mkPackageFlake` hands its adopters `checks.default = <the
          # package's test suite>`. This repository is the library that
          # generates that attribute and had none of its own, because its
          # `checks` are assembled by merging contributors rather than by a
          # single generator call. Being the library is not an exemption from
          # being gated by it.
          #
          # `default` depends on every member of `suite`, so it is the same
          # statement `mkPackageFlake` makes for an adopter: "this package's
          # tests pass". `nix build .#checks.<system>.default` fails if any one
          # of them fails.
          #
          # `formatting` is not a member. treefmt over the whole
          # tree is not a statement about whether the library works, which is
          # why `mkPackageFlake` also keeps it as a sibling of `default` rather
          # than a component.
          default = pkgs.runCommand "cl-nix-forge-suite" { } ''
            # Each member is named in the build script so that it enters this
            # derivation's input closure and is built before this command runs.
            # Recording the paths rather than discarding them keeps the output
            # a readable manifest of what was actually gated.
            ${nixpkgs.lib.concatMapStringsSep "\n" (
              name: "printf '%s %s\\n' ${nixpkgs.lib.escapeShellArg name} ${suite.${name}} >> $out"
            ) (builtins.attrNames suite)}
          '';

          # Restated here rather than left to `mergeAttr`. docs/default.nix
          # already contributes this exact derivation, but only at evaluation
          # time, so nothing reading flake.nix -- a reviewer or
          # check-conformance.sh -- could see that the `orgsite build`
          # gate was wired at all. Same derivation, no second build.
          docs = contributors.docs.checks.docs;
        }
      );
    };
}
