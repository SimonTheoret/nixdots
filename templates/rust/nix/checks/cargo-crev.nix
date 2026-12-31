{ onlineCargoCheck, extraArgs }:
# The sandbox has no crev identity: track `crev/config.yaml`, with `current-id` set, and `crev/proofs`.
# Crev always exits with 255 because it counts the local crate as unverified, so read its report.
# It also reports Git dependencies as local: restrict those with `sources` in `deny.toml`.
onlineCargoCheck "cargo-crev" ''
  export CARGO_CREV_ROOT_DIR_OVERRIDE="$PWD/crev"
  cargo crev verify --dev-dependencies ${extraArgs} > report || test $? -eq 255
  cat report
  if grep -Evq '^(pass|local) ' report; then exit 1; fi
''
