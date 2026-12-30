{
  craneLib,
  coverageToolchain,
  src,
  args,
}:
(craneLib.overrideToolchain coverageToolchain).cargoLlvmCov {
  inherit src;
  inherit (args) nativeBuildInputs buildInputs strictDeps;
  cargoArtifacts = null;
  cargoLlvmCovExtraArgs = "--workspace --lcov --output-path $out";
}
