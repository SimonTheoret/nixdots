# Regression tests that hold for every host of the flake.
{ pkgs, nixosConfigurations }:

let
  inherit (pkgs) lib;

  makeHostCase = isValid: {
    expr = lib.mapAttrs (host: system: isValid host system.config) nixosConfigurations;
    expected = lib.mapAttrs (_: _: true) nixosConfigurations;
  };

  giveUserName = host: nixosConfigurations.${host}._module.specialArgs.userName;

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

    testAdminCanLogInRemotely = makeHostCase (
      host: config:
      config.services.openssh.enable
      && lib.elem 22 config.networking.firewall.allowedTCPPorts
      && lib.elem "wheel" config.users.users.${giveUserName host}.extraGroups
    );
  };
}
