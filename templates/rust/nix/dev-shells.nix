{ pkgs, toolchains }:
{
  default = pkgs.mkShell {
    nativeBuildInputs = [ pkgs.buildPackages.pkg-config ];
    packages = [ toolchains.default ] ++ pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.gdb;
  };
}
