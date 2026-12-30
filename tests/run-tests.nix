# Builds only if every case of `lib.runTests` passes, and prints the failing ones otherwise.
{
  pkgs,
  name,
  cases,
}:

let
  inherit (pkgs) lib;
  failures = lib.runTests cases;
in
pkgs.runCommand name { report = lib.generators.toPretty { } failures; } (
  if failures == [ ] then
    "touch $out"
  else
    ''
      echo "$report" >&2
      exit 1
    ''
)
