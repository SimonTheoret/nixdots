# Checks at evaluation that a valid inventory reaches every machine and that others are rejected.
{ nixpkgs }:

let
  inherit (nixpkgs) lib;
  pkgs = nixpkgs.legacyPackages.x86_64-linux;

  control = {
    address = "10.9.0.1";
    role = "controlPlane";
  };
  worker = {
    address = "10.9.0.2";
    role = "worker";
  };
  valid = { inherit control worker; };
  giveNodesWithWorkerAt =
    address:
    valid
    // {
      worker = worker // {
        inherit address;
      };
    };

  giveConfig =
    nodes: settings:
    let
      machine = lib.nixosSystem {
        modules = [
          ../modules/kubernetes.nix
          settings
          {
            nixpkgs.hostPlatform = "x86_64-linux";
            networking.hostName = lib.mkDefault "worker";
            myKubernetes = {
              inherit nodes;
              node.enable = true;
            };
          }
        ];
      };
    in
    machine.config;
  giveFailures =
    nodes: settings:
    map (failed: failed.message) (
      lib.filter (check: !check.assertion) (giveConfig nodes settings).assertions
    );

  isRejectedFor =
    reason: nodes: settings:
    lib.any (lib.hasInfix reason) (giveFailures nodes settings);
  isWorkerRejectedAt = address: isRejectedFor "outside" (giveNodesWithWorkerAt address) { };
  findsNodes =
    settings:
    let
      inherit ((giveConfig valid settings).networking) hosts;
    in
    hosts.${control.address} or [ ] == [ "control" ] && hosts.${worker.address} or [ ] == [ "worker" ];
  isNameRejected =
    name:
    isRejectedFor "lowercase" (
      valid
      // {
        ${name} = worker // {
          address = "10.9.0.3";
        };
      }
    ) { };
  isAddressRejected =
    address:
    !(builtins.tryEval (builtins.deepSeq (giveFailures (giveNodesWithWorkerAt address) { }) null))
    .success;

  results = {
    valid = !(isRejectedFor "myKubernetes" valid { } || isRejectedFor "swap" valid { });
    nodeFindsNodes = findsNodes { };
    noControlPlane = isRejectedFor "exactly one" { inherit worker; } { };
    noWorker = isRejectedFor "a worker" { inherit control; } { networking.hostName = "control"; };
    twoControlPlanes = isRejectedFor "exactly one" (
      valid
      // {
        other = control // {
          address = "10.9.0.3";
        };
      }
    ) { };
    duplicateAddress = isRejectedFor "distinct" (valid // { other = worker; }) { };
    inPodNetwork = isWorkerRejectedAt "10.1.255.254";
    inServiceNetwork = isWorkerRejectedAt "10.0.0.1";
    besideClusterNetworks = !(isWorkerRejectedAt "10.0.1.0" || isWorkerRejectedAt "10.2.0.0");
    missingMachine = isRejectedFor "contain this machine" valid { networking.hostName = "ghost"; };
    capitalInHostName = !(isRejectedFor "myKubernetes" valid { networking.hostName = "Worker"; });
    swap = isRejectedFor "swap" valid { swapDevices = [ { device = "/dev/sdz"; } ]; };
    zram = isRejectedFor "swap" valid { zramSwap.enable = true; };
    noReversePathCheck = isRejectedFor "open to the LAN" valid {
      networking.firewall.checkReversePath = false;
    };
    noFirewall = isRejectedFor "open to the LAN" valid { networking.firewall.enable = false; };
  }
  // lib.genAttrs [ "Other" "other_node" "-other" "other.lan" ] isNameRejected
  // lib.genAttrs [
    "worker.lan"
    "10.9.0.0/16"
    "fd00::2"
    "10.9.0.256"
    "10.9.0.02"
  ] isAddressRejected;

  failed = lib.attrNames (lib.filterAttrs (_: passed: !passed) results);
in
assert lib.assertMsg (failed == [ ]) "Failed inventory cases: ${toString failed}";
pkgs.emptyFile
