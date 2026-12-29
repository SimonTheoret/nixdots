{ config, lib, ... }:

let
  inherit (lib) mkOption mkIf;
  cfg = config.myNvidia;
in
{
  options.myNvidia = {
    enable = mkOption {
      type = lib.types.bool;
      default = false;
      example = true;
      description = "Use Nvidia drivers.";
    };
  };

  config = mkIf cfg.enable {
    # The VM has no Nvidia GPU, and qemu-vm.nix overrides `videoDrivers`.
    virtualisation.vmVariant.myNvidia.enable = lib.mkForce false;
    virtualisation.vmVariantWithBootLoader.myNvidia.enable = lib.mkForce false;

    services.xserver.videoDrivers = [ "nvidia" ];
    hardware.graphics.enable = true;
    hardware.nvidia = {

      # Modesetting is required.
      modesetting.enable = true;

      # Nvidia power management. Experimental, and can cause sleep/suspend to fail.
      # Enable this if you have graphical corruption issues or application crashes after waking
      # up from sleep. This fixes it by saving the entire VRAM memory to /tmp/ instead
      # of just the bare essentials.
      powerManagement.enable = false;

      # Fine-grained power management. Turns off GPU when not in use.
      # Experimental and only works on modern Nvidia GPUs (Turing or newer).
      powerManagement.finegrained = false;

      # Use the NVidia open source kernel module (not to be confused with the
      # independent third-party "nouveau" open source driver).
      # Support is limited to the Turing and later architectures. Full list of
      # supported GPUs is at:
      # https://github.com/NVIDIA/open-gpu-kernel-modules#compatible-gpus
      # Only available from driver 515.43.04+
      open = true;

      # Enable the Nvidia settings menu,
      # accessible via `nvidia-settings`.
      nvidiaSettings = true;

      # Optionally, you may need to select the appropriate driver version for your specific GPU.
      package = config.boot.kernelPackages.nvidiaPackages.stable;
    };
    # Option definitions.
    # Define what other settings, services and resources should be active.
    # Usually these depend on whether a user of this module chose to "enable" it
    # using the "option" above.
    # Options for modules imported in "imports" can be set here.
    # If `optins` is empty, the module shorthand can be used, making
    # the `config = {...}` not necessary.
  };
}
