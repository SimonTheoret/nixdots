{ pkgs, package }:
let
  executable = pkgs.lib.escapeShellArg (pkgs.lib.getExe package);
in
pkgs.testers.runNixOSTest {
  name = "${package.pname}-vm";
  requiredFeatures.kvm = false;
  nodes.machine.environment.systemPackages = [ package ];

  testScript = ''
    machine.succeed(${builtins.toJSON "test -f ${executable} && test -x ${executable}"})
  '';
}
