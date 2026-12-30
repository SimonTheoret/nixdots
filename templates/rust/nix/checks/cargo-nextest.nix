{ craneLib, args }:
craneLib.cargoNextest (
  args
  // {
    cargoExtraArgs = "--locked --workspace";
    cargoNextestExtraArgs = "--no-tests=pass";
    doInstallCargoArtifacts = false;
  }
)
