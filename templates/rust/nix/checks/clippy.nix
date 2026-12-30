{ craneLib, args }:
craneLib.cargoClippy (
  args
  // {
    cargoClippyExtraArgs = "--workspace --all-targets -- -D warnings";
  }
)
