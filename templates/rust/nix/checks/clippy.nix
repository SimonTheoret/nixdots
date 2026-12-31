{
  craneLib,
  args,
  extraArgs,
}:
craneLib.cargoClippy (args // { cargoClippyExtraArgs = "--all-targets ${extraArgs}"; })
