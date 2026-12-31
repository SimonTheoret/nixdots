{
  craneLib,
  src,
  extraArgs,
}:
craneLib.cargoFmt {
  inherit src;
  cargoExtraArgs = extraArgs;
}
