{
  pkgs,
  toolchains,
  cargoTools,
}:
{
  default = pkgs.mkShell {
    nativeBuildInputs = [ pkgs.buildPackages.pkg-config ];
    buildInputs = [ ];
    packages = [
      toolchains.default
    ]
    ++ cargoTools
    ++ pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.gdb;
  };
  ci = pkgs.mkShell {
    nativeBuildInputs = [ pkgs.buildPackages.pkg-config ];
    buildInputs = [ ];
    packages = [ (toolchains.ci pkgs) ];
  };
}
