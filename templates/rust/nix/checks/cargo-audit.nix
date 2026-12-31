{
  craneLib,
  src,
  advisory-db,
  extraArgs,
}:
craneLib.cargoAudit {
  inherit src advisory-db;
  cargoAuditExtraArgs = "--ignore yanked ${extraArgs}";
}
