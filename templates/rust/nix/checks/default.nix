{
  pkgs,
  src,
  advisory-db,
  ci,
  coverageToolchain,
  package,
  executables,
  enableVm,
  extraArgs,
}:
let
  inherit (pkgs) lib;
  inherit (ci) craneLib args;

  cargoCheck =
    tool: command:
    craneLib.mkCargoDerivation (
      args
      // {
        pnameSuffix = "-${tool}";
        nativeBuildInputs = args.nativeBuildInputs ++ [ pkgs.${tool} ];
        doInstallCargoArtifacts = false;
        buildPhaseCargoCommand = command;
      }
    );

  toolChecks = {
    fmt = import ./fmt.nix {
      inherit craneLib src;
      extraArgs = extraArgs.fmt;
    };
    clippy = import ./clippy.nix {
      inherit craneLib args;
      extraArgs = extraArgs.clippy;
    };
    test = import ./test.nix {
      inherit craneLib args;
      extraArgs = extraArgs.test;
    };
    cargo-audit = import ./cargo-audit.nix {
      inherit craneLib src advisory-db;
      extraArgs = extraArgs.cargo-audit;
    };
    cargo-deny = import ./cargo-deny.nix {
      inherit craneLib src;
      extraArgs = extraArgs.cargo-deny;
    };
    cargo-vet = import ./cargo-vet.nix {
      inherit cargoCheck;
      extraArgs = extraArgs.cargo-vet;
    };
    cargo-expand = import ./cargo-expand.nix {
      inherit cargoCheck;
      extraArgs = extraArgs.cargo-expand;
    };
    cargo-insta = import ./cargo-insta.nix {
      inherit cargoCheck;
      extraArgs = extraArgs.cargo-insta;
    };
    cargo-nextest = import ./cargo-nextest.nix {
      inherit craneLib args;
      extraArgs = extraArgs.cargo-nextest;
    };
    cargo-llvm-cov = import ./cargo-llvm-cov.nix {
      inherit pkgs args;
      extraArgs = extraArgs.cargo-llvm-cov;
      coverageCraneLib = craneLib.overrideToolchain coverageToolchain;
    };
  };
  unknownTools = lib.subtractLists (builtins.attrNames toolChecks) (builtins.attrNames extraArgs);
in
lib.throwIf (
  unknownTools != [ ]
) "checkExtraArgs has no check named: ${toString unknownTools}" toolChecks
// lib.optionalAttrs (enableVm && pkgs.stdenv.hostPlatform.isLinux) {
  vm = import ./vm.nix { inherit pkgs package executables; };
}
