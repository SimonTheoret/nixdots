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
	bash -c 'source ./routines/lib.sh; require_host_age_key "$@"' -- "$@"
}

expect_failure() {
	local message=$1 output
	shift
	if output=$("$@" 2>&1) || [[ "$output" != *"$message"* ]]; then
		printf 'FAIL: %s\nexpected failure: %s\ngot: %s\n' "$*" "$message" "$output" >&2
		exit 1
	fi
}

check_host withoutSecret
expect_failure "Could not evaluate the configuration of ghost" check_host ghost
expect_failure "Specify the Host/Specialization" check_host

for guarded in "check_host withSecret" "./boot" "./switch" "./bootstrap withSecret"; do
	# shellcheck disable=SC2086 # Splits the arguments.
	NIXOS_CONF=withSecret expect_failure "Age key missing at $KEY_FILE" $guarded
done

# A remote deployment gets past the key check, up to the missing nh.
check_host withSecret --target-host=server
NIXOS_CONF=withSecret expect_failure "nh: command not found" ./switch --target-host server

for forwarded in --target-host --target-host=server; do
	NIXOS_CONF=withSecret expect_failure "Age key missing at $KEY_FILE" \
		./switch --dry -- --option bash-prompt "$forwarded"
done

expect_failure "Age key missing at $KEY_FILE" check_host withSecret --target-hostx

mkdir -p "$(dirname "$KEY_FILE")"
echo "existing key" >"$KEY_FILE"
check_host withSecret

# decrypt never overwrites a key.
expect_failure "File $KEY_FILE already exists" ./decrypt
[[ $(<"$KEY_FILE") == "existing key" ]]

# decrypt asks for the passphrase on the terminal, and only the owner can read the key.
rm "$KEY_FILE"
gpg --batch --symmetric --passphrase "a passphrase" --output key.gpg <<<"decrypted key"
script --quiet --return --command ./decrypt /dev/null <<<"a passphrase"
[[ $(<"$KEY_FILE") == "decrypted key" ]]
[[ $(stat --format=%a "$KEY_FILE") == 600 ]]
