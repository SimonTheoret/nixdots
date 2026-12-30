{ pkgs }:
let
  toolchainFile = ../rust-toolchain.toml;
  toolchain =
    let
      config = if builtins.pathExists toolchainFile then pkgs.lib.importTOML toolchainFile else { };
      settings = config.toolchain or { };
      channel = settings.channel or null;
    in
    pkgs.lib.throwIfNot (
      builtins.isString channel && channel != ""
    ) "Set toolchain.channel in rust-toolchain.toml to the project's Rust version." settings;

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
