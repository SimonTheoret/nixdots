{
  lib,
  cargoCheck,
  mainProgram,
}:
cargoCheck "cargo-expand" ''
  mkdir -p "$out"
  cargo expand --locked --profile "$CARGO_PROFILE" --bin ${lib.escapeShellArg mainProgram} > "$out/expanded.rs"
''
