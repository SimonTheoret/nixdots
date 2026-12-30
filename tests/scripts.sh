# Runs in a copy of the repository, whose flake it replaces with fake hosts.
set -euo pipefail

KEY_FILE=$HOME/.config/sops/age/keys.txt

cat >flake.nix <<EOF
{
  outputs = _: {
    nixosConfigurations = {
      withSecret.config.sops = { secrets.wifi = { }; age.keyFile = "$KEY_FILE"; };
      withoutSecret.config.sops = { secrets = { }; age.keyFile = "$KEY_FILE"; };
    };
  };
}
EOF

check_host() {
	bash -c 'source ./routines/lib.sh; require_host_age_key "$@"; echo accepted' -- "$@"
}

expect() {
	local expected=$1 output
	shift
	output=$("$@" 2>&1) || true
	if [[ "$output" != *"$expected"* ]]; then
		printf 'FAIL: %s\nexpected: %s\ngot: %s\n' "$*" "$expected" "$output" >&2
		exit 1
	fi
}

expect accepted check_host withoutSecret
expect "Age key missing at $KEY_FILE" check_host withSecret
expect "Could not evaluate the configuration of ghost" check_host ghost
expect "Specify the Host/Specialization" check_host

mkdir -p "$(dirname "$KEY_FILE")"
echo "existing key" >"$KEY_FILE"
expect accepted check_host withSecret

# decrypt never overwrites a key.
expect "File $KEY_FILE already exists" bash ./decrypt
[[ $(<"$KEY_FILE") == "existing key" ]]
