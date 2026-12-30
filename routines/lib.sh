#! /usr/bin/env bash

failure() {
	local msg=$1
	echo "${msg}" >&2
	exit 1
}

require_age_key() {
	local key_file=$1
	[[ -f "$key_file" ]] || failure "Age key missing at ${key_file}. Run ./decrypt first."
}

# Args: host, then the `nh` arguments.
# Hosts that declare no sops secret need no key. A remote deployment reads the key on the target, not here.
require_host_age_key() {
	local host=${1:?"Specify the Host/Specialization"}
	shift
	local arg
	for arg in "$@"; do
		if [[ "$arg" == -- ]]; then break; fi
		if [[ "$arg" == --target-host || "$arg" == --target-host=* ]]; then return 0; fi
	done

	local key_file
	key_file=$(nix --extra-experimental-features "nix-command flakes" eval --raw \
		".#nixosConfigurations.${host}.config.sops" \
		--apply 'sops: if sops.secrets == { } then "" else sops.age.keyFile') ||
		failure "Could not evaluate the configuration of ${host}."

	if [[ -n "$key_file" ]]; then
		require_age_key "$key_file"
	fi
}
