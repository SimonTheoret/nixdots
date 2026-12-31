{
  craneLib,
  src,
  extraArgs,
}:
craneLib.cargoDeny {
  inherit src;
  cargoDenyExtraArgs = extraArgs;
}
