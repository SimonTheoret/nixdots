{
  pkgs,
  coverageCraneLib,
  args,
  cargoLlvmCovExtraArgs ? "--lcov --output-path $out",
  extraArgs,
}:
let
  # Coverage instruments the dependencies too, so it cannot reuse the artifacts of the other checks.
  cargoArtifacts = coverageCraneLib.buildDepsOnly (
    args
    // {
      # buildDepsOnly overrides pnameSuffix.
      pname = "${(coverageCraneLib.crateNameFromCargoToml { inherit (args) src; }).pname}-llvm-cov";
      nativeBuildInputs = args.nativeBuildInputs ++ [ pkgs.cargo-llvm-cov ];
      buildPhaseCargoCommand = "cargoWithProfile llvm-cov test --locked --no-report";
      doCheck = false;
    }
  );
in
coverageCraneLib.cargoLlvmCov (
  args
  // {
    inherit cargoArtifacts;
    cargoLlvmCovExtraArgs = "${cargoLlvmCovExtraArgs} ${extraArgs}";
  }
)
