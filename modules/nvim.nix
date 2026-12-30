{
  config,
  lib,
  pkgsUnstable,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.myNeovim;
in
{
  options.myNeovim = {
    enable = mkEnableOption "Neovim for development";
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
