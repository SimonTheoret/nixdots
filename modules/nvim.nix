{
  config,
  lib,
  pkgsUnstable,
  ...
}:
let
  inherit (lib) mkOption mkIf;
  cfg = config.myNeovim;
in
{
  options.myNeovim = {
    enable = mkOption {
      type = lib.types.bool;
      default = false;
      example = true;
      description = "Configure Neovim for development";
    };
  };

  config = mkIf cfg.enable {
    environment.systemPackages = with pkgsUnstable; [
      cmake # Needed to build some plugins
      tree-sitter
      nodejs_24
      glib
      gcc
      lua-language-server
      ast-grep
      neovim
      # luajitPackages.luarocks
    ];
  };
}
