{ pkgs, package }:
pkgs.testers.runNixOSTest {
  name = "${package.pname}-vm";
  requiredFeatures.kvm = false;
  nodes.machine.environment.systemPackages = [ package ];

  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.succeed("${pkgs.lib.getExe package} --help")
  '';
}
