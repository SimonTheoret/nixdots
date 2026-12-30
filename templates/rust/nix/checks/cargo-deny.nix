{ craneLib, src }:
craneLib.cargoDeny {
  inherit src;
  cargoExtraArgs = "--locked";
  cargoDenyChecks = "bans sources";
}
