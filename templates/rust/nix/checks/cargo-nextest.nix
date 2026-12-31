{
  craneLib,
  args,
  extraArgs,
}:
craneLib.cargoNextest (args // { cargoNextestExtraArgs = extraArgs; })
