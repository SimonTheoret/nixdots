{ pkgs, craneLib }:
{
  default = craneLib.devShell {
    packages = pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.gdb;
  };
}
