{
  craneLib,
  args,
  cargoClippyExtraArgs ? "--all-targets",
  extraArgs,
}:
craneLib.cargoClippy (args // { cargoClippyExtraArgs = "${cargoClippyExtraArgs} ${extraArgs}"; })
