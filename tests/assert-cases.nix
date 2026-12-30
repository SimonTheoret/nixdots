# Runs `lib.runTests` cases at evaluation, and reports every failing one.
{ pkgs, cases }:

let
  inherit (pkgs) lib;
  failures = lib.runTests cases;
in
assert lib.assertMsg (failures == [ ]) "Failed cases: ${lib.generators.toPretty { } failures}";
pkgs.emptyFile
