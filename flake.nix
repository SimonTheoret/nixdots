{
  description = "Nixos config flake";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    hyprland.url = "github:hyprwm/Hyprland";
    helix-master.url = "github:helix-editor/helix/master";
    helix-master.inputs.nixpkgs.follows = "nixpkgs-unstable";
    niri-wallpaper.url = "github:SimonTheoret/niri-wallpaper-nix";
    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      flake-utils,
      helix-master,
      niri-wallpaper,
      ...
    }@inputs:
    let
      inherit (self) outputs;
      forAllSystems = nixpkgs.lib.genAttrs [
        "aarch64-linux"
        "x86_64-linux"
        "aarch64-darwin"
      ];
      scripts = nixpkgs.legacyPackages.x86_64-linux.callPackage ./packages/scripts/scripts.nix { };
    in
    {

      nixosConfigurations.desktop = nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit inputs outputs;
          userName = "simon";
          hostName = "desktop";

          pkgsUnstable = import nixpkgs-unstable {
            system = "x86_64-linux";
            config.allowUnfree = true;
          };
        };
        modules = [
          ./profiles/desktop.nix
        ];
      };

      nixosConfigurations.laptop = nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit inputs outputs;
          userName = "simon";
          hostName = "laptop";
          pkgsUnstable = import nixpkgs-unstable {
            system = "x86_64-linux";
            config.allowUnfree = true;
          };
        };
        modules = [
          ./profiles/laptop.nix
        ];
      };

      nixosConfigurations.slowServer = nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit inputs outputs;
          userName = "simon";
          hostName = "server";
          serverName = "slowServer";
          pkgsUnstable = import nixpkgs-unstable {
            system = "x86_64-linux";
            config.allowUnfree = true;

          };
        };
        modules = [
          ./profiles/slowserver.nix
        ];
      };

      devShells = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell { };
        }
      );

      packages.x86_64-linux = scripts.commands;

      checks.x86_64-linux.modules = import ./tests/modules.nix {
        inherit inputs;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
      checks.x86_64-linux.module-vms = import ./tests/module-vms.nix {
        inherit inputs;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
      checks.x86_64-linux.wifi = import ./tests/wifi.nix {
        inherit inputs;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
      checks.x86_64-linux.kubernetes = nixpkgs.legacyPackages.x86_64-linux.testers.runNixOSTest ./tests/kubernetes.nix;
      checks.x86_64-linux.kubernetes-vm = nixpkgs.legacyPackages.x86_64-linux.testers.runNixOSTest ./tests/kubernetes-vm.nix;
      checks.x86_64-linux.kubernetes-inventory = import ./tests/kubernetes-inventory.nix {
        inherit nixpkgs;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
      checks.x86_64-linux.scripts = nixpkgs.legacyPackages.x86_64-linux.testers.shellcheck {
        name = "scripts";
        src = scripts.source;
      };
      checks.x86_64-linux.hosts = import ./tests/hosts.nix {
        inherit (self) nixosConfigurations;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
      checks.x86_64-linux.host-boots = import ./tests/host-boots.nix {
        inherit nixpkgs;
        inherit (self) nixosConfigurations;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
      checks.x86_64-linux.host-vms = import ./tests/host-vms.nix {
        inherit (self) nixosConfigurations;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
    };
}
