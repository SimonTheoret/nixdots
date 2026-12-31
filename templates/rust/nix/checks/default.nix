{
  pkgs,
  src,
  advisory-db,
  ci,
  coverageToolchain,
  package,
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

  # Nix gives only fixed-output derivations network access, and reruns them only when their name
  # changes, so the name includes the source hash.
  onlineCargoCheck =
    tool: command:
    craneLib.mkCargoDerivation {
      inherit src;
      inherit (pkgs.emptyDirectory) outputHash outputHashAlgo outputHashMode;
      name = "${tool}-${builtins.unsafeDiscardStringContext (baseNameOf "${src}")}";
      nativeBuildInputs = [
        pkgs.cacert
        pkgs.${tool}
      ];
      strictDeps = true;
      cargoArtifacts = null;
      cargoVendorDir = null;
      doInstallCargoArtifacts = false;
      buildPhaseCargoCommand = command;
    };
in
{
  fmt = import ./fmt.nix { inherit craneLib src; };
  clippy = import ./clippy.nix { inherit craneLib args; };
  test = import ./test.nix { inherit craneLib args; };
  cargo-audit = import ./cargo-audit.nix { inherit craneLib src advisory-db; };
  cargo-crev = import ./cargo-crev.nix { inherit onlineCargoCheck; };
  cargo-deny = import ./cargo-deny.nix { inherit craneLib src; };
  cargo-outdated = import ./cargo-outdated.nix { inherit onlineCargoCheck; };
  cargo-vet = import ./cargo-vet.nix { inherit cargoCheck; };
  cargo-expand = import ./cargo-expand.nix { inherit cargoCheck; };
  cargo-insta = import ./cargo-insta.nix { inherit cargoCheck; };
  cargo-nextest = import ./cargo-nextest.nix { inherit craneLib args; };
  cargo-llvm-cov = import ./cargo-llvm-cov.nix {
    inherit args;
    coverageCraneLib = craneLib.overrideToolchain coverageToolchain;
  };
}
// lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  vm = import ./vm.nix { inherit pkgs package; };
}
