{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.myAudio;
in
{
  imports = [ ];

  options.myAudio = {
    guiControls = mkEnableOption "pavucontrol to control audio in a GUI. Set automatically if `config.myUi.useGUI=true`";
    enable = mkEnableOption "audio";

    noiseCanceling = mkEnableOption "noise canceling with NoiseTorch";
  };

  config = mkIf cfg.enable {
    security.rtkit.enable = true;

    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      jack.enable = true;
      wireplumber.enable = true;
    };

    myAudio.guiControls = config.myUi.useGUI; # Used by default pavucontrol in a GUI environment

    services.playerctld.enable = true;

    programs.noisetorch.enable = cfg.noiseCanceling && cfg.enable;

    environment.systemPackages =
      with pkgs;
      [ pamixer ] ++ pkgs.lib.optionals (cfg.guiControls) [ pavucontrol ];
  };
}
