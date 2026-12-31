# Builds the VM of `preview` for every host, and checks that the secrets of the host exist.
{ pkgs, nixosConfigurations }:

let
  inherit (pkgs) lib;

  giveBuilds =
    host:
    { config, ... }:
    pkgs.linkFarm host {
      inherit (config.system.build)
        vm
        # sops-nix looks up each secret here. The VM has no Wi-Fi, hence none of its secrets.
        sops-nix-manifest
        sops-nix-users-manifest
        ;
    };
in
pkgs.linkFarm "host-vms" (lib.mapAttrs giveBuilds nixosConfigurations)
