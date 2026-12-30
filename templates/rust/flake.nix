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
      toolchain = (builtins.fromTOML (builtins.readFile ./rust-toolchain.toml)).toolchain;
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
        manifest = (builtins.fromTOML (builtins.readFile ./Cargo.toml)).package;
        src = lib.cleanSourceWith {
          src = lib.cleanSource ./.;
          filter =
            path: _:
            !builtins.elem path [
              (toString ./target)
              (toString ./.direnv)
            ];
        };

        defaultToolchain = pkgs.rust-bin.fromRustupToolchain toolchain;
        ciToolchainConfig = toolchain // {
          profile = "minimal";
          components = [
            "clippy"
            "rustfmt"
          ];
          targets = [ ];
        };
        ciToolchain = p: p.rust-bin.fromRustupToolchain ciToolchainConfig;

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
                cargoCheckCommand = "true";
                doCheck = testDeps;
                cargoTestExtraArgs = "--workspace --no-run";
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
            rustToolchain =
              p:
              p.rust-bin.fromRustupToolchain {
                inherit (toolchain) channel;
                profile = "minimal";
                targets = lib.optional buildPkgs.stdenv.hostPlatform.isStatic buildPkgs.stdenv.hostPlatform.rust.rustcTarget;
              };
          };
        native = releaseFor pkgs;
        static = (releaseFor pkgs.pkgsStatic).package;
        ci = buildFor {
          buildPkgs = pkgs;
          rustToolchain = ciToolchain;
          testDeps = true;
        };
        coverageCrane = ci.craneLib.overrideToolchain (
          p: p.rust-bin.fromRustupToolchain (ciToolchainConfig // { components = [ "llvm-tools-preview" ]; })
        );
        imagePackage = if enableStatic then static else native.package;

        cargoCheck =
          tool: command:
          ci.craneLib.mkCargoDerivation (
            ci.args
            // {
              pnameSuffix = "-${tool}";
              nativeBuildInputs = ci.args.nativeBuildInputs ++ [ pkgs.${tool} ];
              doInstallCargoArtifacts = false;
              buildPhaseCargoCommand = command;
            }
          );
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
            tag = lib.replaceStrings [ "+" ] [ "-" ] imagePackage.version;
            contents = [
              imagePackage
              pkgs.cacert
            ];
            config = {
              Entrypoint = [ (lib.getExe imagePackage) ];
              Env = [ "SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt" ];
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

        checks = {
          fmt = ci.craneLib.cargoFmt {
            inherit src;
            cargoExtraArgs = "--all";
          };
          clippy = ci.craneLib.cargoClippy (
            ci.args
            // {
              cargoClippyExtraArgs = "--workspace --all-targets -- -D warnings";
            }
          );
          test = ci.craneLib.cargoTest (ci.args // { cargoTestExtraArgs = "--workspace"; });
          cargo-deny = ci.craneLib.cargoDeny {
            inherit src;
            cargoExtraArgs = "--locked";
            cargoDenyChecks = "bans sources";
          };
          cargo-audit = ci.craneLib.cargoAudit {
            inherit src advisory-db;
          };
          cargo-expand = cargoCheck "cargo-expand" ''
            mkdir -p "$out"
            cargo expand --locked --profile "$CARGO_PROFILE" --bin ${lib.escapeShellArg native.package.meta.mainProgram} > "$out/expanded.rs"
          '';
          cargo-insta = cargoCheck "cargo-insta" ''
            cargo insta test --check --workspace --release
            mkdir -p "$out"
          '';
          cargo-nextest = ci.craneLib.cargoNextest (
            ci.args
            // {
              cargoExtraArgs = "--locked --workspace";
              cargoNextestExtraArgs = "--no-tests=pass";
              doInstallCargoArtifacts = false;
            }
          );
          cargo-llvm-cov = coverageCrane.cargoLlvmCov {
            inherit src;
            inherit (ci.args) nativeBuildInputs buildInputs strictDeps;
            cargoArtifacts = null;
            cargoLlvmCovExtraArgs = "--workspace --lcov --output-path $out";
          };
        }
        // lib.optionalAttrs (builtins.pathExists ./supply-chain/config.toml) {
          cargo-vet = cargoCheck "cargo-vet" ''
            cargo vet --locked --frozen --no-minimize-exemptions
            mkdir -p "$out"
          '';
        }
        // lib.optionalAttrs isLinux {
          vm = pkgs.testers.runNixOSTest (
            import ./vm-test.nix {
              inherit lib;
              package = native.package;
            }
          );
        };

        devShells.default = pkgs.mkShell {
          nativeBuildInputs = [ pkgs.buildPackages.pkg-config ];
          buildInputs = [ ];
          packages = [
            defaultToolchain
          ]
          ++ cargoTools
          ++ lib.optional isLinux pkgs.gdb;
        };
        devShells.ci = pkgs.mkShell {
          nativeBuildInputs = [ pkgs.buildPackages.pkg-config ];
          buildInputs = [ ];
          packages = [ (ciToolchain pkgs) ];
        };

        formatter = pkgs.nixfmt;
      }
    );
}
