{ lib, pkgs }:
{
  #   root     :: source root containing the site or its parent directory.
  #   orgsite  :: orgsite derivation for the target system.
  #   fileset  :: fileset ? null -- select files under root; null uses root.
  #   siteDir  :: String ? "." -- site directory relative to root.
  #   pname    :: String ? "docs-site" -- site package name.
  #   version  :: String ? "unstable" -- site package version.
  #   meta     :: attrs ? { } -- site package metadata.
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
