{
  config,
  lib,
  # pkgs,
  pkgsUnstable,
  # inputs,
  ...
}:
let
  # helix-master = inputs.helix-master;
  inherit (lib) mkEnableOption mkIf;
  cfg = config.myHelix;
in
{
  options.myHelix = {
    enable = mkEnableOption "Helix for development";
  };

  config = mkIf cfg.enable {
    environment.systemPackages = [
      pkgsUnstable.helix
      # helix-master.helix.packages.
      # helix-master.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };
}
