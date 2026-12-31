# Replaces the secrets of a test machine, as the real ones need the key of the user.
secrets:
{ config, pkgs, ... }:

let
  inherit (pkgs) lib;

  encrypted =
    pkgs.runCommand "fake-secrets"
      {
        nativeBuildInputs = [
          pkgs.age
          pkgs.sops
        ];
        plain = builtins.toJSON secrets;
        passAsFile = [ "plain" ];
      }
      ''
        mkdir $out
        age-keygen -o $out/key.txt
        sops encrypt --age "$(age-keygen -y $out/key.txt)" \
          --input-type json --output-type yaml $plainPath >$out/secrets.yaml
      '';
in
{
  sops = {
    defaultSopsFile = lib.mkForce "${encrypted}/secrets.yaml";
    # Otherwise the evaluation has to build the file.
    validateSopsFiles = false;
  };
  system.activationScripts = lib.mkIf (config.sops.secrets != { }) {
    installAgeKey = "install -Dm600 ${encrypted}/key.txt ${config.sops.age.keyFile}";
    setupSecrets.deps = [ "installAgeKey" ];
  };
}
