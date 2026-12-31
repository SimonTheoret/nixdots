{
  pkgs,
  package,
  executables,
}:
pkgs.lib.throwIf (executables == [ ]) "The VM check needs at least one executable."
  pkgs.testers.runNixOSTest
  {
    name = "${package.pname}-vm";
    requiredFeatures.kvm = false;
    nodes.machine.environment.systemPackages = [ package ];

    testScript = pkgs.lib.concatMapStringsSep "\n" (
      executable: ''machine.succeed("test -x ${package}/bin/${executable}")''
    ) executables;
  }
