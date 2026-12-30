# Lints the maintenance scripts, and tests their age key checks with a real Nix.
{
  lib,
  runCommand,
  nix,
  shellcheck,
}:

let
  scripts = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../boot
      ../bootstrap
      ../build
      ../check
      ../clean
      ../decrypt
      ../edit_secrets
      ../preview
      ../repair
      ../routines
      ../switch
      ../update
    ];
  };
in
runCommand "test-scripts"
  {
    nativeBuildInputs = [
      nix
      shellcheck
    ];
  }
  ''
    cp -r ${scripts} repo
    chmod -R +w repo
    patchShebangs repo
    cd repo
    shellcheck --external-sources --severity=warning $(find . -type f)

    export HOME=$PWD/home
    export NIX_REMOTE="local?root=$PWD/nix-root"
    bash ${./scripts.sh}
    touch $out
  ''
