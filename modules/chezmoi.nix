{
  config,
  pkgs,
  lib,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.myChezMoi;
in
{
  options.myChezMoi = {
    enable = mkEnableOption "Chezmoi to manage dotfiles";
  };

  config = mkIf cfg.enable {
    environment.systemPackages = [ pkgs.chezmoi ];
  };
}
