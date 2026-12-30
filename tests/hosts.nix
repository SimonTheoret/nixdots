# Regression tests that hold for every host of the flake.
{ pkgs, nixosConfigurations }:

let
  inherit (pkgs) lib;

  giveFacts =
    { config, _module, ... }:
    {
      # The scripts pass $NIXOS_CONF as the flake output to build.
      nixosConf = config.environment.variables.NIXOS_CONF;
      # Evaluating the VM of `preview` throws when it is broken.
      hasVm = lib.isString config.system.build.vm.drvPath;
      isSshReachable =
        config.services.openssh.enable && lib.elem 22 config.networking.firewall.allowedTCPPorts;
      isUserAdmin = lib.elem "wheel" config.users.users.${_module.specialArgs.userName}.extraGroups;
    };

  write = name: hosts: pkgs.writeText name (lib.generators.toPretty { } hosts);
in
pkgs.testers.testEqualContents {
  assertion = "every host and its VM evaluate, and its user can administer it";
  actual = write "actual" (lib.mapAttrs (_: giveFacts) nixosConfigurations);
  expected = write "expected" (
    lib.mapAttrs (host: _: {
      nixosConf = host;
      hasVm = true;
      isSshReachable = true;
      isUserAdmin = true;
    }) nixosConfigurations
  );
}
