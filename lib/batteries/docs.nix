{ lib, pkgs }:
{
  mkOrgsiteDocs =
    {
      root,
      orgsite,
      fileset ? null,
      siteDir ? ".",
      pname ? "docs-site",
      version ? "unstable",
      meta ? { },
    }:
    pkgs.stdenvNoCC.mkDerivation {
      inherit pname version meta;
      src = if fileset != null then lib.fileset.toSource { inherit root fileset; } else root;
      nativeBuildInputs = [ orgsite ];
      buildPhase = ''
        runHook preBuild
        cd ${lib.escapeShellArg siteDir}
        orgsite build "$PWD" "$out"
        runHook postBuild
      '';
      dontInstall = true;
    };
}
