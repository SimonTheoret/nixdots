{
  craneLib,
  src,
  advisory-db,
  cargoAuditExtraArgs ? "--ignore yanked",
  extraArgs,
}:
craneLib.cargoAudit {
  inherit src advisory-db;
  cargoAuditExtraArgs = "${cargoAuditExtraArgs} ${extraArgs}";
}
