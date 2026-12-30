{
  lib,
  craneLib,
  src,
}:
let
  denyFile = ../../deny.toml;
  denyConfig = if builtins.pathExists denyFile then lib.importTOML denyFile else { };
  unknownGitPolicy = denyConfig.sources.unknown-git or null;
in
lib.throwIfNot
  (lib.elem unknownGitPolicy [
    "deny"
    "warn"
    "allow"
  ])
  ''Set sources.unknown-git in deny.toml to "deny", "warn", or "allow".''
  (
    craneLib.cargoDeny {
      inherit src;
      cargoExtraArgs = "--locked";
      cargoDenyChecks = "bans sources";
    }
  )
