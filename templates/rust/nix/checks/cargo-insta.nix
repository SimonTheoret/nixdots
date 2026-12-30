{ cargoCheck }:
cargoCheck "cargo-insta" ''
  cargo insta test --check --workspace --release
  mkdir -p "$out"
''
