{
  description = "Rust application with cached Nix builds and checks";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flake-utils.url = "github:numtide/flake-utils";
    crane.url = "github:ipetkov/crane/v0.24.0";
    advisory-db = {
      url = "github:RustSec/advisory-db";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      rust-overlay,
      flake-utils,
      crane,
      advisory-db,
      ...
    }:
    let
      enableStatic = true;
      enableAuditable = true;
    in
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ rust-overlay.overlays.default ];
        };
        inherit (pkgs) lib;
        inherit (pkgs.stdenv.hostPlatform) isLinux;
        manifest =
          lib.throwIfNot (builtins.pathExists ./Cargo.toml)
            "Create and track Cargo.toml before building the Rust package."
            (
              (lib.importTOML ./Cargo.toml).package
                or (throw "Add a [package] to Cargo.toml for the Rust application.")
            );
        src = builtins.seq manifest (
          lib.throwIfNot (builtins.pathExists ./Cargo.lock)
            "Generate and track Cargo.lock before running the Nix builds and checks."
            (
              lib.cleanSourceWith {
                src = lib.cleanSource ./.;
                filter =
                  path: _:
                  !builtins.elem path [
                    (toString ./target)
                    (toString ./.direnv)
                  ];
              }
            )
        );
        toolchains = import ./nix/toolchains.nix { inherit pkgs; };

        cargoCommands = {
          cargo-audit = "audit";
          cargo-crev = "crev verify";
          cargo-deny = "deny --locked check bans sources";
          cargo-expand = "expand --locked";
          cargo-insta = "insta test --check --workspace";
          cargo-nextest = "nextest run --locked --workspace --no-tests=pass";
          cargo-llvm-cov = "llvm-cov --locked --workspace";
          cargo-outdated = "outdated --workspace --exit-code 1";
          cargo-vet = "vet --locked --no-minimize-exemptions";
        };
        cargoTools = lib.attrVals (builtins.attrNames cargoCommands) pkgs;

        buildFor =
          {
            buildPkgs,
            rustToolchain,
            testDeps ? false,
          }:
          let
            craneLib = (crane.mkLib buildPkgs).overrideToolchain rustToolchain;
            commonArgs = {
              inherit src;
              nativeBuildInputs = [ buildPkgs.buildPackages.pkg-config ];
              buildInputs = [ ];
              strictDeps = true;
            };
            cargoArtifacts = craneLib.buildDepsOnly (
              commonArgs
              // {
                doCheck = testDeps;
              }
            );
            args = commonArgs // {
              inherit cargoArtifacts;
            };
          in
          {
            inherit args craneLib;
            package = craneLib.buildPackage (
              args
              // {
                doCheck = false;
                meta.mainProgram = manifest.default-run or manifest.name;
              }
              // lib.optionalAttrs enableAuditable {
                nativeBuildInputs = args.nativeBuildInputs ++ [ buildPkgs.buildPackages.cargo-auditable ];
                cargoBuildCommand = ''cargo auditable build --profile "$CARGO_PROFILE"'';
              }
            );
          };
        releaseFor =
          buildPkgs:
          buildFor {
            inherit buildPkgs;
            rustToolchain = toolchains.release buildPkgs;
          };
        native = releaseFor pkgs;
        static = (releaseFor pkgs.pkgsStatic).package;
        ci = buildFor {
          buildPkgs = pkgs;
          rustToolchain = toolchains.ci;
          testDeps = true;
        };
        imagePackage = if enableStatic then static else native.package;
      in
      {
        packages = {
          default = native.package;
        }
        // lib.optionalAttrs (enableStatic && isLinux) {
          inherit static;
        }
        // lib.optionalAttrs isLinux {
          dockerImage = pkgs.dockerTools.buildLayeredImage {
            name = lib.toLower manifest.name;
            tag = imagePackage.version;
            contents = [
              imagePackage
            ];
            config = {
              Entrypoint = [ (lib.getExe imagePackage) ];
            };
          };
        };

        apps = lib.mapAttrs (name: command: {
          type = "app";
          meta.description = "Run cargo ${command}";
          program = lib.getExe (
            pkgs.writeShellApplication {
              inherit name;
              runtimeInputs = [ pkgs.nix ];
              text = ''exec nix develop --extra-experimental-features "nix-command flakes" "path:${self}" --command cargo ${command} "$@"'';
            }
          );
        }) cargoCommands;

        checks = import ./nix/checks {
          inherit
            pkgs
            src
            advisory-db
            ci
            ;
          coverageToolchain = toolchains.coverage;
          package = native.package;
        };

        devShells = import ./nix/dev-shells.nix {
          inherit pkgs toolchains cargoTools;
        };

        formatter = pkgs.nixfmt;
      }
    );
}
