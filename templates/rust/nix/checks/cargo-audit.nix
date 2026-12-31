{
  craneLib,
  src,
  advisory-db,
}:
craneLib.cargoAudit { inherit src advisory-db; }
