{
  description = "Nixos config flake";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    hyprland.url = "github:hyprwm/Hyprland";
    helix-master.url = "github:helix-editor/helix/master";
    helix-master.inputs.nixpkgs.follows = "nixpkgs-unstable";
    niri-wallpaper.url = "git+https://codeberg.org/vyn/niri-wallpaper?ref=refs/pull/5/head";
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
        "x86_64-darwin"
        "aarch64-darwin"
      ];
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

      checks.x86_64-linux.kubernetes-inventory = import ./tests/kubernetes-inventory.nix {
        inherit nixpkgs;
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

      checks.x86_64-linux.modules = import ./tests/modules.nix {
        inherit inputs;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
      checks.x86_64-linux.scripts =
        nixpkgs.legacyPackages.x86_64-linux.callPackage ./tests/scripts.nix
          { };
      checks.x86_64-linux.server = nixpkgs.legacyPackages.x86_64-linux.testers.runNixOSTest {
        imports = [ ./tests/server.nix ];
        node.specialArgs = {
          inherit inputs;
          userName = "simon";
          hostName = "server";
          pkgsUnstable = nixpkgs-unstable.legacyPackages.x86_64-linux;
        };
      };
      checks.x86_64-linux.hosts = import ./tests/hosts.nix {
        inherit (self) nixosConfigurations;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
    };
}
