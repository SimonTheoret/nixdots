{ onlineCargoCheck, extraArgs }:
onlineCargoCheck "cargo-outdated" "cargo outdated --exit-code 1 ${extraArgs}"
