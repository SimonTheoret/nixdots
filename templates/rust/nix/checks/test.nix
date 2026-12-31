{
  craneLib,
  args,
  extraArgs,
}:
craneLib.cargoTest (args // { cargoTestExtraArgs = extraArgs; })
