{ cargoCheck }:
cargoCheck "cargo-vet" ''
  cargo vet --locked --frozen --no-minimize-exemptions
  mkdir -p "$out"
''
