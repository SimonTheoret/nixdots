{ pkgs, toolchains }:
{
  default = pkgs.mkShell {
    packages = [ toolchains.default ] ++ pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.gdb;
  };
}
