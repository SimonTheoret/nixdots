{
  config,
  lib,
  hostName,
  sops-nix,
  ...
}:

let
  inherit (lib) mkOption mkIf;
  cfg = config.myWireless;
in
{
  options.myWireless = {

    enable = mkOption {
      type = lib.types.bool;
      default = false;
      example = false;
      description = "Activate wireless configuration with NetworkManager";
    };
    style = mkOption {
      type = lib.types.enum [
        "declarative"
        "imperative"
      ];
      default = "declarative";
      example = "imperative";
      description = "Configure network manager declaratively";
    };
  };
  config = mkIf cfg.enable {
    networking.hostName = "${hostName}"; # Define your hostname.
    networking.networkmanager.enable = (cfg.style == "imperative"); # Gives nmcli and nmtui
    networking.wireless = mkIf (cfg.style == "declarative") {
      allowAuxiliaryImperativeNetworks = true;
      enable = true;
      networks = {
        "${sops-nix.secrets.wifi_name}" = {
          psk = "${sops-nix.secrets.wifi_password}";
        };
      };
    };

  };
}
