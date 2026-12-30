{ pkgs }:
let
  toolchainFile = ../rust-toolchain.toml;
  toolchain =
    if builtins.pathExists toolchainFile then
      (pkgs.lib.importTOML toolchainFile).toolchain
    else
      {
        channel = "stable";
        profile = "minimal";
        components = [
          "clippy"
          "llvm-tools-preview"
          "rust-analyzer"
          "rust-src"
          "rustfmt"
        ];
      };

  ciConfig = toolchain // {
    profile = "minimal";
    components = [
      "clippy"
      "rustfmt"
    ];
    targets = [ ];
  };
in
{
  default = pkgs.rust-bin.fromRustupToolchain toolchain;
  ci = p: p.rust-bin.fromRustupToolchain ciConfig;
  coverage =
    p: p.rust-bin.fromRustupToolchain (ciConfig // { components = [ "llvm-tools-preview" ]; });
  release =
    buildPkgs: p:
    p.rust-bin.fromRustupToolchain {
      inherit (toolchain) channel;
      profile = "minimal";
      targets = pkgs.lib.optional buildPkgs.stdenv.hostPlatform.isStatic buildPkgs.stdenv.hostPlatform.rust.rustcTarget;
    };
}
