# Regression tests that hold for every host of the flake.
{ pkgs, nixosConfigurations }:

let
  inherit (pkgs) lib;

  makeHostCase = isValid: {
    expr = lib.mapAttrs (host: system: isValid host system.config) nixosConfigurations;
    expected = lib.mapAttrs (_: _: true) nixosConfigurations;
  };

  declaredSecrets = lib.concatMap (
    line:
    let
      key = builtins.match "([A-Za-z0-9_-]+):.*" line;
    in
    lib.optionals (key != null) key
  ) (lib.splitString "\n" (builtins.readFile ../secrets/secrets.yaml));

  giveCacheHost = lib.removePrefix "https://";
in
import ./assert-cases.nix {
  inherit pkgs;
  cases = {
    # The scripts pass $NIXOS_CONF as the flake output to build.
    testNixosConfNamesTheHost = makeHostCase (
      host: config: config.environment.variables.NIXOS_CONF == host
    );

    # `preview` builds a VM, which has no Nvidia GPU.
    testVmEvaluates = makeHostCase (
      _: config: lib.isString (builtins.unsafeDiscardStringContext config.system.build.vm.drvPath)
    );
    testVmHasNoNvidia = makeHostCase (
      _: config:
      !(
        config.virtualisation.vmVariant.myNvidia.enable
        || config.virtualisation.vmVariantWithBootLoader.myNvidia.enable
      )
    );

    testSecretsExist = makeHostCase (
      _: config: lib.all (name: lib.elem name declaredSecrets) (lib.attrNames config.sops.secrets)
    );
    # `decrypt` installs the key there.
    testAgeKeyIsWhereDecryptPutsIt = makeHostCase (
      _: config: config.sops.age.keyFile == "/home/simon/.config/sops/age/keys.txt"
    );

    testCachesAreTrusted = makeHostCase (
      _: config:
      lib.all (
        cache:
        lib.any (lib.hasPrefix (giveCacheHost (lib.removeSuffix "/" cache))) config.nix.settings.trusted-public-keys
      ) config.nix.settings.substituters
    );

    testAdminCanLogInRemotely = makeHostCase (
      _: config:
      config.services.openssh.enable
      && lib.elem 22 config.networking.firewall.allowedTCPPorts
      && lib.elem "wheel" config.users.users.simon.extraGroups
    );
  };
}
