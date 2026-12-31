{
  coverageCraneLib,
  args,
  cargoLlvmCovExtraArgs ? "--lcov --output-path $out",
  extraArgs,
}:
coverageCraneLib.cargoLlvmCov (
  args
  // {
    cargoArtifacts = null;
    cargoLlvmCovExtraArgs = "${cargoLlvmCovExtraArgs} ${extraArgs}";
  }
)
