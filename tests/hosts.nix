# Regression tests that hold for every host of the flake.
{ pkgs, nixosConfigurations }:

let
  inherit (pkgs) lib;
  json = pkgs.formats.json { };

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
in
pkgs.testers.testEqualContents {
  assertion = "every host and its VM evaluate, and its user can administer it";
  actual = json.generate "actual" (lib.mapAttrs (_: giveFacts) nixosConfigurations);
  expected = json.generate "expected" (
    lib.mapAttrs (host: _: {
      nixosConf = host;
      # Evaluating the VM of `preview` throws when it is broken.
      hasVm = true;
      isSshReachable = true;
      isUserAdmin = true;
    }) nixosConfigurations
  );
}
