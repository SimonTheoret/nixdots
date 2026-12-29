{
  config,
  pkgs,
  lib,
  pkgsUnstable,
  ...
}:
let
  inherit (lib) mkOption mkIf;
  inherit (pkgs.lib) optionals;
  cfg = config.myDevTools;
in
{
  options.myDevTools = {

    enable = mkOption {
      type = lib.types.bool;
      default = true;
      example = false;
      description = "Packages used to create a development environment";
    };

    kbConfigSoftware = mkOption {
      type = lib.types.bool;
      default = false;
      example = true;
      description = "Enable Bazecore for configuring a dygma keyboard";
    };
    drawingTools = mkOption {
      type = lib.types.bool;
      default = false;
      example = true;
      description = "Enable Draw.io and Drawy";
    };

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
