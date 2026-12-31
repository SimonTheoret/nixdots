{
  pkgs,
  craneLib,
  src,
}:
# Nix gives only fixed-output derivations network access, which this needs to reach crates.io.
# It reruns them only when their name changes, so the name includes the source hash.
craneLib.mkCargoDerivation {
  inherit src;
  inherit (pkgs.emptyDirectory) outputHash outputHashAlgo outputHashMode;
  name = "cargo-outdated-${builtins.unsafeDiscardStringContext (baseNameOf "${src}")}";
  nativeBuildInputs = [
    pkgs.cacert
    pkgs.cargo-outdated
  ];
  strictDeps = true;
  cargoArtifacts = null;
  cargoVendorDir = null;
  doInstallCargoArtifacts = false;
  buildPhaseCargoCommand = "cargo outdated --workspace --exit-code 1";
}
