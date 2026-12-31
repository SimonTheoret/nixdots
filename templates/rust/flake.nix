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
      enableDockerImage = true;
      enableVm = true;
      # Extra arguments for the tool behind each check, e.g. clippy = "-- -D warnings".
      # cargo-deny and fmt take only options placed before `check` and `--`: configure the rest in
      # deny.toml and rustfmt.toml.
      checkExtraArgs = {
        cargo-audit = "";
        cargo-crev = "";
        cargo-deny = "";
        cargo-expand = "";
        cargo-insta = "";
        cargo-llvm-cov = "";
        cargo-nextest = "";
        cargo-outdated = "";
        cargo-vet = "";
        clippy = "";
        fmt = "";
        test = "";
      };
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
        # Programs that the VM check expects. List those in src/bin here too.
        executables = map (bin: bin.name) ((lib.importTOML ./Cargo.toml).bin or [ manifest ]);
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
              nativeBuildInputs = [ ];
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
                meta.mainProgram = manifest.default-run or (builtins.head executables);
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
        // lib.optionalAttrs (enableDockerImage && isLinux) {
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

        checks = import ./nix/checks {
          inherit
            pkgs
            src
            advisory-db
            ci
            enableVm
            executables
            ;
          coverageToolchain = toolchains.coverage;
          package = native.package;
          extraArgs = checkExtraArgs;
        };

        devShells = import ./nix/dev-shells.nix {
          inherit pkgs;
          craneLib = (crane.mkLib pkgs).overrideToolchain toolchains.default;
        };

        formatter = pkgs.nixfmt;
      }
    );
}
