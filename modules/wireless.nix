{
  config,
  lib,
  hostName,
  ...
}:

let
  inherit (lib) mkOption mkIf;
  cfg = config.myWireless;
  needsWifiSecret = cfg.style == "declarative" && config.networking.wireless.enable;
in
{
  imports = [ ./secrets.nix ];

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
    sops.secrets.wifi_password = mkIf needsWifiSecret { };
    sops.templates."wireless.conf" = mkIf needsWifiSecret {
      content = "wifi_password=${config.sops.placeholder.wifi_password}";
      owner = "wpa_supplicant";
      restartUnits = [ "wpa_supplicant.service" ];
    };
    networking.wireless = mkIf (cfg.style == "declarative") {
      allowAuxiliaryImperativeNetworks = true;
      enable = true;
      secretsFile = config.sops.templates."wireless.conf".path;
      networks."NOKIA-FE90".pskRaw = "ext:wifi_password";
    };

  };
}
