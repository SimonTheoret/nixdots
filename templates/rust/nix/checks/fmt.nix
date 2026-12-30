{ craneLib, src }:
craneLib.cargoFmt {
  inherit src;
  cargoExtraArgs = "--all";
}
