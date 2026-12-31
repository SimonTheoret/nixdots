{ cargoCheck, extraArgs }: cargoCheck "cargo-vet" "cargo vet --locked --frozen ${extraArgs}"
