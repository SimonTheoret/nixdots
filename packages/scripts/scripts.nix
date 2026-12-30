# The maintenance scripts, with the tools they need. Run them from the root of this repository.
{
  lib,
  writeShellApplication,
  gnupg,
  nh,
  sops,
}:

let
  root = ../..;
  names = [
    "boot"
    "bootstrap"
    "build"
    "check"
    "clean"
    "decrypt"
    "edit_secrets"
    "preview"
    "repair"
    "switch"
    "update"
  ];
  source = lib.fileset.toSource {
    inherit root;
    fileset = lib.fileset.unions (map (path: root + "/${path}") (names ++ [ "routines" ]));
  };
in
{
  inherit source;
  commands = lib.genAttrs names (
    name:
    writeShellApplication {
      inherit name;
      runtimeInputs = [
        gnupg
        nh
        sops
      ];
      text = ''exec ${source}/${name} "$@"'';
    }
  );
}
