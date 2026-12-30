{
  config,
  pkgs,
  lib,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.mySpotify;
in
{
  options.mySpotify = {
    enable = mkEnableOption "spotify";
  };

  config = mkIf cfg.enable {
    environment.systemPackages = pkgs.lib.optionals (cfg.enable) [
      pkgs.spotify
    ];
  };
}
