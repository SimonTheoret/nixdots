{
  lib,
  craneLib,
  src,
  advisory-db,
}:
let
  auditFile = ../../.cargo/audit.toml;
  auditConfig = if builtins.pathExists auditFile then lib.importTOML auditFile else { };
  ignoredAdvisories = auditConfig.advisories.ignore or null;
in
lib.throwIfNot (builtins.isList ignoredAdvisories && lib.all builtins.isString ignoredAdvisories)
  "Set advisories.ignore in .cargo/audit.toml to a list of advisory IDs. Use [] to ignore none."
  (craneLib.cargoAudit { inherit src advisory-db; })
