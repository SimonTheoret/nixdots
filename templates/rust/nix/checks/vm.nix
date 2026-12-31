{
  pkgs,
  package,
  executables,
}:
pkgs.testers.runNixOSTest {
  name = "${package.pname}-vm";
  requiredFeatures.kvm = false;
  nodes.machine.environment.systemPackages = [ package ];

  testScript = pkgs.lib.concatMapStringsSep "\n" (
    executable: ''machine.succeed("test -x /run/current-system/sw/bin/${executable}")''
  ) executables;
}
