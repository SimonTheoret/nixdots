{
  coverageCraneLib,
  args,
  extraArgs,
}:
coverageCraneLib.cargoLlvmCov (
  args
  // {
    cargoArtifacts = null;
    cargoLlvmCovExtraArgs = "--lcov --output-path $out ${extraArgs}";
  }
)
