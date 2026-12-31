{ pkgs, package }:
let
  verifyArtifacts = pkgs.writeShellApplication {
    name = "verify-artifacts";
    text = ''
      shopt -s nullglob
      executables=(${package}/bin/*)
      libraries=(${package}/lib/*.so)
      test "$((''${#executables[@]} + ''${#libraries[@]}))" -gt 0
      for executable in "''${executables[@]}"; do
        test -x "$executable"
        test "$(realpath "$(type -P "$(basename "$executable")")")" = "$(realpath "$executable")"
      done
      for library in "''${libraries[@]}"; do
        ${pkgs.lib.getExe pkgs.stdenv.cc} -x c - -x none "$library" -o "$(mktemp)" <<< 'int main(void) { return 0; }'
      done
    '';
  };
in
pkgs.testers.runNixOSTest {
  name = "${package.pname}-vm";
  requiredFeatures.kvm = false;
  nodes.machine.environment.systemPackages = [ package ];

  testScript = ''
    machine.succeed("${pkgs.lib.getExe verifyArtifacts}")
  '';
}
