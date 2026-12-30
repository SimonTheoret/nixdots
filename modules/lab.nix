{
  pkgs,
  lib,
  config,
  ...
}:

let
  inherit (lib) mkEnableOption mkIf optionals;
  cfg = config.myLab;
  plane = (pkgs.callPackage ../packages/plane/plane.nix { });
  searxng = (pkgs.callPackage ../packages/searxng/searxng.nix { });
  appflowy = (pkgs.callPackage ../packages/appflowy/appflowy.nix { });
in
{

  options.myLab = {
    enable = mkEnableOption "HomeLab";
    plane = mkEnableOption "Plane";
    searxng = mkEnableOption "Searxng";
    appflowy = mkEnableOption "Appflowy";
    tailscale = mkEnableOption "Tailscale";
  };

  config = mkIf (cfg.enable && config.myVirtualisation.enable) {

    systemd.services.plane = mkIf (cfg.plane) {
      wantedBy = [ "multi-user.target" ];
      after = [
        "docker.service"
        "docker.socket"
      ];
      serviceConfig = {
        ExecStart = "${plane}/bin/plane start";
      };

    };
    systemd.services.searxng = mkIf (cfg.searxng) {
      wantedBy = [ "multi-user.target" ];
      after = [
        "docker.service"
        "docker.socket"
      ];
      serviceConfig = {
        ExecStart = "${searxng}/bin/searxng -v start";
      };

    };
    systemd.services.appflowy = mkIf (cfg.appflowy) {
      wantedBy = [ "multi-user.target" ];
      after = [
        "docker.service"
        "docker.socket"
      ];
      serviceConfig = {
        ExecStart = "${appflowy}/bin/appflowy -v start";
      };
    };
    services.tailscale = mkIf (cfg.tailscale) {
      enable = true;
    };

    networking.firewall.enable = true;

    environment.systemPackages = [
    ]
    ++ optionals (cfg.plane) [ plane ]
    ++ optionals (cfg.searxng) [ searxng ]
    ++ optionals (cfg.appflowy) [ appflowy ];

  };
}
