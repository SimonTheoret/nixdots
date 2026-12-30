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
in
{
  fmt = import ./fmt.nix { inherit craneLib src; };
  clippy = import ./clippy.nix { inherit craneLib args; };
  test = import ./test.nix { inherit craneLib args; };
  cargo-expand = import ./cargo-expand.nix {
    inherit lib cargoCheck;
    mainProgram = package.meta.mainProgram;
  };
  cargo-insta = import ./cargo-insta.nix { inherit cargoCheck; };
  cargo-nextest = import ./cargo-nextest.nix { inherit craneLib args; };
  cargo-llvm-cov = import ./cargo-llvm-cov.nix {
    inherit
      craneLib
      coverageToolchain
      src
      args
      ;
  };
}
// lib.optionalAttrs (builtins.pathExists ../../deny.toml) {
  cargo-deny = import ./cargo-deny.nix { inherit craneLib src; };
}
// lib.optionalAttrs (builtins.pathExists ../../.cargo/audit.toml) {
  cargo-audit = import ./cargo-audit.nix { inherit craneLib src advisory-db; };
}
// lib.optionalAttrs (builtins.pathExists ../../supply-chain/config.toml) {
  cargo-vet = import ./cargo-vet.nix { inherit cargoCheck; };
}
// lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
  vm = import ./vm.nix { inherit pkgs package; };
}
