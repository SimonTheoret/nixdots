{
  config,
  lib,
  pkgsUnstable,
  ...
}:

let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.myVirtualisation;
in
{
  options.myVirtualisation = {

    enable = mkEnableOption "Docker, Docker-Compose and Podman";
  };

  config = mkIf cfg.enable {

    virtualisation.podman = {
      enable = true;
      autoPrune.enable = true;
    };

    virtualisation.docker = {
      enable = true;
      package = pkgsUnstable.docker;
      rootless.enable = true;
    };
    # System users, such as the greeter, have no subordinate IDs for rootless Docker.
    systemd.user.services.docker.unitConfig.ConditionUser = lib.mkForce "!@system";
    hardware.nvidia-container-toolkit.enable = config.myNvidia.enable;

    # The VM has no Nvidia GPU, and qemu-vm.nix overrides `videoDrivers`.
    virtualisation.vmVariant.myNvidia.enable = lib.mkForce false;
    virtualisation.vmVariantWithBootLoader.myNvidia.enable = lib.mkForce false;

    hardware.graphics.enable32Bit = config.myNvidia.enable; # Necessary for enableNvidia

    environment.systemPackages = with pkgsUnstable; [
      docker-compose
    ];
  };
}
