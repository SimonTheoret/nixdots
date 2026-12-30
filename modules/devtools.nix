{
  config,
  pkgs,
  lib,
  pkgsUnstable,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  inherit (pkgs.lib) optionals;
  cfg = config.myDevTools;
in
{
  options.myDevTools = {

    enable = mkEnableOption "packages used to create a development environment" // {
      default = true;
    };

    kbConfigSoftware = mkEnableOption "Bazecore for configuring a dygma keyboard";
    drawingTools = mkEnableOption "Draw.io and Drawy";

  };

  config = mkIf cfg.enable {
    programs.direnv = {
      silent = false;
      loadInNixShell = true;
      enableFishIntegration = true;
      nix-direnv.enable = true;
    };

    services.lorri.enable = false;

    services.pcscd.enable = true;
    programs.gnupg.agent = {
      enable = true;
      enableSSHSupport = false;
    };
    programs.fzf = {
      keybindings = true;
      fuzzyCompletion = true;
    };

    environment.systemPackages =
      with pkgs;
      [ python315 ]
      ++ [
        pkgsUnstable.eza
        pkgsUnstable.gnumake
        pkgsUnstable.direnv
        pkgsUnstable.fd
        pkgsUnstable.fzf
        pkgsUnstable.bat
        pkgsUnstable.ripgrep
        pkgsUnstable.btop
        pkgsUnstable.tldr
        pkgsUnstable.prettier
        pkgsUnstable.bash-language-server
        pkgsUnstable.shellharden
        pkgsUnstable.shellcheck
        pkgsUnstable.shfmt
        pkgsUnstable.delta
        pkgsUnstable.yazi
        pkgsUnstable.scooter
        pkgsUnstable.dust
        pkgsUnstable.yaml-language-server
        pkgsUnstable.docker-language-server
        pkgsUnstable.systemctl-tui
        pkgsUnstable.nix-fast-build
        pkgsUnstable.charles
        pkgsUnstable.claude-code
        pkgsUnstable.codex
        pkgsUnstable.herdr
        pkgsUnstable.herdr-core
        pkgsUnstable.herdr-desktop
        pkgsUnstable.jq
        pkgsUnstable.gh
        pkgsUnstable.tuicr
        pkgsUnstable.adrs
      ]
      ++ [
        pkgsUnstable.lazygit
        pkgsUnstable.gitui
        pkgsUnstable.zellij
      ]
      ++ optionals (config.myVirtualisation.enable) [ pkgs.lazydocker ]
      ++ optionals (config.myUi.useGUI && cfg.drawingTools) [
        pkgs.drawio
        pkgs.drawy
      ]
      ++ optionals (config.myDevTools.kbConfigSoftware) [
        pkgs.bazecor
      ];
  };
}
