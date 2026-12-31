# Unit tests of the inventory of `myKubernetes`: a valid one reaches every machine, others are rejected.
{ nixpkgs, pkgs }:

let
  inherit (pkgs) lib;

  control = {
    address = "10.9.0.1";
    role = "controlPlane";
  };
  worker = {
    address = "10.9.0.2";
    role = "worker";
  };
  valid = { inherit control worker; };
  unusedAddress = "10.9.0.3";
  giveNodesWithWorkerAt =
    address:
    valid
    // {
      worker = worker // {
        inherit address;
      };
    };

  clientOnly.myKubernetes = {
    node.enable = lib.mkForce false;
    client.enable = true;
  };

  giveVmNamed = name: {
    networking.hostName = "control";
    myKubernetes.vm = {
      enable = true;
      uplink = "eth0";
      joinTokenFile = "/run/join-token";
      inherit name;
    };
  };

  evaluate =
    nodes: settings:
    (nixpkgs.lib.nixosSystem {
      modules = [
        ../modules/kubernetes.nix
        settings
        {
          nixpkgs.hostPlatform = "x86_64-linux";
          system.stateVersion = lib.trivial.release;
          networking.hostName = lib.mkDefault "worker";
          # NixOS rejects a machine that cannot boot.
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "/dev/sda";
            fsType = "ext4";
          };
          myKubernetes = {
            inherit nodes;
            node.enable = true;
          };
        }
      ];
    }).config;

  # Extracts of the messages of the module.
  reasons = {
    controlPlane = "exactly one control plane";
    worker = "contain a worker";
    duplicate = "distinct addresses";
    network = "outside the networks";
    name = "lowercase";
    machine = "contain this machine";
    vm = "contain the virtual machine";
    swap = "swap enabled";
    firewall = "open to the LAN";
  };
  # Keeps the whole message of an unexpected failure.
  giveReason =
    message: lib.findFirst (reason: lib.hasInfix reason message) message (lib.attrValues reasons);
  giveRejections =
    nodes: settings:
    map (failed: giveReason failed.message) (
      lib.filter (check: !check.assertion) (evaluate nodes settings).assertions
    );
  isAddressAccepted =
    address:
    (builtins.tryEval (evaluate (giveNodesWithWorkerAt address) { }).myKubernetes.nodes.worker.address)
    .success;

  giveCase = nodes: settings: expected: {
    expr = giveRejections nodes settings;
    inherit expected;
  };
  giveHostsCase = settings: {
    expr = lib.getAttrs [ control.address worker.address ] (evaluate valid settings).networking.hosts;
    expected = {
      ${control.address} = [ "control" ];
      ${worker.address} = [ "worker" ];
    };
  };
  giveWorkerCase = address: giveCase (giveNodesWithWorkerAt address) { };
  giveNameCase =
    name:
    lib.nameValuePair "testNodeName-${name}" (
      giveCase (
        valid
        // {
          ${name} = worker // {
            address = unusedAddress;
          };
        }
      ) { } [ reasons.name ]
    );
  giveAddressCase =
    expected: address:
    lib.nameValuePair "testAddress-${address}" {
      expr = isAddressAccepted address;
      inherit expected;
    };
in
import ./run-tests.nix {
  inherit pkgs;
  name = "test-kubernetes-inventory";
  cases = {
    testValid = giveCase valid { } [ ];
    testNodeFindsNodes = giveHostsCase { };
    testClientFindsNodes = giveHostsCase clientOnly;

    testNoControlPlane = giveCase { inherit worker; } { } [ reasons.controlPlane ];
    testNoControlPlaneOnClient = giveCase { inherit worker; } clientOnly [ reasons.controlPlane ];
    testTwoControlPlanes = giveCase (
      valid
      // {
        other = control // {
          address = unusedAddress;
        };
      }
    ) { } [ reasons.controlPlane ];
    testNoWorker = giveCase { inherit control; } { networking.hostName = "control"; } [
      reasons.worker
    ];
    testDuplicateAddress = giveCase (valid // { other = worker; }) { } [ reasons.duplicate ];

    testInPodNetwork = giveWorkerCase "10.1.255.254" [ reasons.network ];
    testInServiceNetwork = giveWorkerCase "10.0.0.1" [ reasons.network ];
    testAfterServiceNetwork = giveWorkerCase "10.0.1.0" [ ];
    testAfterPodNetwork = giveWorkerCase "10.2.0.0" [ ];

    testMissingMachine = giveCase valid { networking.hostName = "ghost"; } [ reasons.machine ];
    testCapitalInHostName = giveCase valid { networking.hostName = "Worker"; } [ ];

    testVm = giveCase valid (giveVmNamed "worker") [ ];
    testMissingVm = giveCase valid (giveVmNamed "ghost") [ reasons.vm ];
    testControlPlaneVm = giveCase valid (giveVmNamed "control") [ reasons.vm ];

    testSwap = giveCase valid { swapDevices = [ { device = "/dev/sdz"; } ]; } [ reasons.swap ];
    testZram = giveCase valid { zramSwap.enable = true; } [ reasons.swap ];
    testNoReversePathCheck = giveCase valid { networking.firewall.checkReversePath = false; } [
      reasons.firewall
    ];
    testNoFirewall = giveCase valid { networking.firewall.enable = false; } [ reasons.firewall ];
  }
  // lib.listToAttrs (
    map giveNameCase [
      "Other"
      "other_node"
      "-other"
      "other.lan"
    ]
    # `tryEval` hides why an address fails, so a valid one must pass the same way.
    ++ [ (giveAddressCase true worker.address) ]
    ++ map (giveAddressCase false) [
      "worker.lan"
      "10.9.0.0/16"
      "fd00::2"
      "10.9.0.256"
      "10.9.0.02"
    ]
  );
}
