{
  config,
  lib,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.myCron;
in
{
  options.myCron = {
    enable = mkEnableOption "cronjobs";
  };

  config = mkIf cfg.enable {
    services.cron = {
      enable = true;
      systemCronJobs = [ ];
    };
  };
}
