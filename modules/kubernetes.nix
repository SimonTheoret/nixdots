{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib) mkOption mkIf types;
  cfg = config.myKubernetes;

  apiServerPort = 6443;
  kubeletPort = config.services.kubernetes.kubelet.port;
  certificateIssuerPort = config.services.cfssl.port;
  flannelVxlanPort = 8472;

  nodeName = lib.toLower config.networking.hostName;
  controlPlaneNames = lib.attrNames (
    lib.filterAttrs (_: node: node.role == "controlPlane") cfg.nodes
  );
  controlPlaneName = lib.head controlPlaneNames;
  # The fallback only lets evaluation reach the assertion about a missing node.
  thisNode =
    cfg.nodes.${nodeName} or {
      address = "0.0.0.0";
      role = "worker";
    };
  isControlPlane = thisNode.role == "controlPlane";

  ipv4Octet = "(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])";
  ipv4Address = types.strMatching "(${ipv4Octet}[.]){3}${ipv4Octet}";

  issuerDir = config.services.cfssl.dataDir;
  issuerRenewalSeconds = 90 * 24 * 60 * 60;
  podTokenKey = "${config.services.kubernetes.dataDir}/pod-token-key.pem";
  # Docker adopts a containerd that listens on the default path, and loses its own images.
  containerdSocket = "/run/containerd/kubernetes.sock";
  systemCertificates = lib.filterAttrs (
    _: certificate: lib.hasPrefix "system:" certificate.CN
  ) config.services.kubernetes.pki.certs;

  nodeType = types.submodule {
    options = {
      address = mkOption {
        type = ipv4Address;
        example = "192.168.18.20";
        description = "Static LAN IPv4 address of the node.";
      };
      role = mkOption {
        type = types.enum [
          "controlPlane"
          "worker"
        ];
        description = ''
          Manages the cluster or runs its workload. Moving the control plane starts an empty cluster:
          delete `/var/lib/{cfssl,etcd,kubernetes/secrets}` on every node and `/var/lib/kubernetes-vm` on
          hosts of virtual machines, switch, reboot, join again.
        '';
      };
    };
  };

  openPortTo =
    sources: protocol: port:
    lib.concatMapStrings (source: ''
      iptables -A nixos-fw -p ${protocol} -s ${source} --dport ${toString port} -j nixos-fw-accept
    '') sources;
  # In a chain that NixOS rebuilds, and before kube-proxy translates the address of a service.
  dropOutsideTrafficTo = lib.concatMapStrings (network: ''
    iptables -t mangle -I nixos-fw-rpfilter ! -s ${podNetwork} -d ${network} -j DROP
  '');
  nodeAddresses = lib.mapAttrsToList (_: node: node.address) cfg.nodes;
  podNetwork = config.services.kubernetes.clusterCidr;
  clusterNetworks = [
    podNetwork
    config.services.kubernetes.apiserver.serviceClusterIpRange
  ];
  anyIpv4 = "0.0.0.0/0";
  giveSubnet =
    prefixLength: address:
    let
      number = lib.foldl' (sum: octet: sum * 256 + lib.toInt octet) 0 (lib.splitString "." address);
      size = lib.foldl' (product: _: product * 2) 1 (lib.range 1 (32 - prefixLength));
    in
    number / size;
  isInNetwork =
    network: address:
    let
      parts = lib.splitString "/" network;
      prefixLength = lib.toInt (lib.last parts);
    in
    giveSubnet prefixLength address == giveSubnet prefixLength (lib.head parts);

  vmInterface = "k8s-vm";
  vmUser = "kubernetes-vm";
  vmStateDir = "/var/lib/${vmUser}";
  vmMonitor = "${vmStateDir}/monitor";
  # Link-local: only the VM uses this address of the host.
  vmGateway = "169.254.1.1";
  vmNameservers = [
    "1.1.1.1"
    "9.9.9.9"
  ];
  uplinkCheckSeconds = 5;
  vmCores = 6;
  vmMemoryMiB = 6 * 1024;
  vmDiskMiB = 100 * 1000 * 1000 * 1000 / (1024 * 1024);
  vmAddress = cfg.nodes.${cfg.vm.name}.address;
  joinToken = "join-token";
  vmSystem = pkgs.nixos (
    { config, modulesPath, ... }:
    {
      imports = [
        "${modulesPath}/virtualisation/qemu-vm.nix"
        ./kubernetes.nix
      ];

      myKubernetes = {
        inherit (cfg) nodes;
        node.enable = true;
      };

      networking = {
        hostName = cfg.vm.name;
        useDHCP = false;
        nameservers = vmNameservers;
        usePredictableInterfaceNames = false;
        interfaces.eth0.ipv4.addresses = [
          {
            address = vmAddress;
            prefixLength = 32;
          }
        ];
        defaultGateway = {
          address = vmGateway;
          interface = "eth0";
        };
      };
      # Off by default in a VM, whose clock is late after the host sleeps.
      services.timesyncd.enable = lib.mkForce true;

      # Does the work of `nixos-kubernetes-node-join`.
      systemd.services.kubernetes-join = {
        description = "Install the token that joins the cluster";
        requiredBy = [ "kube-certmgr-bootstrap.service" ];
        before = [ "kube-certmgr-bootstrap.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          LoadCredential = joinToken;
        };
        script = ''
          install -Dm600 "$CREDENTIALS_DIRECTORY/${joinToken}" ${config.services.kubernetes.secretsPath}/apitoken.secret
        '';
      };

      virtualisation = {
        cores = vmCores;
        memorySize = vmMemoryMiB;
        diskSize = vmDiskMiB;
        graphics = false;
        # The default also shares writable directories, which escape the limit of the disk.
        sharedDirectories = lib.mkForce {
          nix-store = {
            source = builtins.storeDir;
            target = "/nix/.ro-store";
            securityModel = "none";
          };
        };
        qemu.networkingOptions = lib.mkForce [
          "-netdev tap,id=lan,ifname=${vmInterface},script=no,downscript=no"
          "-device virtio-net-pci,netdev=lan"
        ];
        qemu.options = [
          "-monitor unix:${vmMonitor},server,nowait"
          "-fw_cfg name=opt/io.systemd.credentials/${joinToken},file=$CREDENTIALS_DIRECTORY/${joinToken}"
        ];
      };

      documentation.enable = false;
      system.stateVersion = lib.trivial.release;
    }
  );
  # QEMU stops at once on SIGTERM, as if the VM lost its power. A VM that boots ignores the request.
  shutDownVm = pkgs.writeShellApplication {
    name = "shut-down-kubernetes-vm";
    runtimeInputs = [ pkgs.socat ];
    text = ''
      while kill -0 "$MAINPID" 2>/dev/null; do
        echo system_powerdown | socat - UNIX-CONNECT:${vmMonitor} || true
        sleep 1
      done
    '';
  };

  printAdminKubeconfig = pkgs.writeShellApplication {
    name = "print-admin-kubeconfig";
    runtimeInputs = [ config.services.kubernetes.package ];
    text = "kubectl --kubeconfig /etc/kubernetes/cluster-admin.kubeconfig config view --raw --flatten -o json";
  };

  fetchedKubeconfig = "$HOME/.kube/${cfg.client.clusterName}.yaml";
  fetchKubeconfig = pkgs.writeShellApplication {
    name = "fetch-kubeconfig";
    runtimeInputs = [
      pkgs.jq
      pkgs.kubectl
      pkgs.openssh
    ];
    text = ''
      umask 077
      mkdir -p "$HOME/.kube"
      partial=$(mktemp "${fetchedKubeconfig}.XXXXXX")
      trap 'rm -f "$partial"' EXIT
      # Upstream's names, `local` and `cluster-admin`, hide behind the same names in `~/.kube/config`.
      ssh ${controlPlaneName} sudo -n print-admin-kubeconfig |
        jq --arg name ${cfg.client.clusterName} '(.clusters, .users, .contexts)[].name = $name
          | .contexts[].context = { cluster: $name, user: $name }
          | ."current-context" = $name' >"$partial"
      # Keep the other clusters of this file: kubectl saves them here if `~/.kube/config` is missing.
      merged=$(KUBECONFIG="$partial:${fetchedKubeconfig}" kubectl config view --raw)
      echo "$merged" >"$partial"
      mv "$partial" "${fetchedKubeconfig}"
    '';
  };
in
{
  options.myKubernetes = {
    nodes = mkOption {
      type = types.attrsOf nodeType;
      default = { };
      description = "Every node of the cluster, by host name.";
    };
    node.enable = lib.mkEnableOption "this machine as the cluster node named after its host name";
    vm = {
      enable = lib.mkEnableOption "a virtual machine on this machine that joins the cluster as a worker";
      name = mkOption {
        type = types.str;
        default = "${nodeName}-vm";
        defaultText = "<host name>-vm";
        description = "Name of the virtual machine in `myKubernetes.nodes`, with an unused address of the LAN.";
      };
      uplink = mkOption {
        type = types.str;
        example = "wlan0";
        description = "Network interface of this machine on the LAN, wired or wireless.";
      };
      joinTokenFile = mkOption {
        type = types.str;
        description = "Runtime path of a copy of `/var/lib/cfssl/apitoken.secret` of the control plane.";
      };
    };
    client.enable = lib.mkEnableOption ''
      the tools to administer the cluster from this machine, whose credentials expire within
      30 days: run `fetch-kubeconfig` again when kubectl asks you to log in'';
    client.clusterName = mkOption {
      type = types.strMatching "[-a-z0-9]+";
      default = "homelab";
      description = "Local name of the cluster, its user and its context in the kubeconfig of this machine.";
    };
  };

  config = lib.mkMerge [
    (mkIf (cfg.node.enable || cfg.client.enable || cfg.vm.enable) {
      assertions = [
        {
          # The certificate issuer of services.kubernetes only supports one.
          assertion = lib.length controlPlaneNames == 1;
          message = "myKubernetes.nodes must contain exactly one control plane.";
        }
        {
          assertion = lib.any (node: node.role == "worker") (lib.attrValues cfg.nodes);
          message = "myKubernetes.nodes must contain a worker: the control plane runs no workload.";
        }
        {
          assertion = lib.allUnique nodeAddresses;
          message = "myKubernetes.nodes must have distinct addresses.";
        }
        {
          assertion = !lib.any (network: lib.any (isInNetwork network) nodeAddresses) clusterNetworks;
          message = "myKubernetes.nodes must have addresses outside the networks of pods and services, ${toString clusterNetworks}.";
        }
        {
          # Kubernetes refuses the capitals and underscores that networking.hostName allows.
          assertion = lib.all (name: builtins.match "[a-z0-9]([-a-z0-9]*[a-z0-9])?" name != null) (
            lib.attrNames cfg.nodes
          );
          message = "myKubernetes.nodes must have names made of lowercase letters, digits and dashes.";
        }
        {
          assertion = cfg.node.enable -> cfg.nodes ? ${nodeName};
          message = "myKubernetes.nodes must contain this machine, ${nodeName}.";
        }
      ];

      networking.hosts = lib.mapAttrs' (name: node: lib.nameValuePair node.address [ name ]) cfg.nodes;
    })

    (mkIf cfg.node.enable {
      assertions = [
        {
          assertion = config.swapDevices == [ ] && !config.zramSwap.enable;
          message = "The kubelet of ${nodeName} does not start with swap enabled.";
        }
        {
          assertion =
            config.networking.firewall.enable && config.networking.firewall.checkReversePath != false;
          message = "The pods of ${nodeName} are open to the LAN without networking.firewall and its checkReversePath.";
        }
      ];

      services.kubernetes = {
        easyCerts = true;
        roles = [ (if isControlPlane then "master" else "node") ];
        masterAddress = controlPlaneName;
        apiserverAddress = "https://${controlPlaneName}:${toString apiServerPort}";
        kubelet = {
          hostname = nodeName;
          nodeIp = thisNode.address;
          containerRuntimeEndpoint = "unix://${containerdSocket}";
          # For the metrics of containers, which ignore the endpoint above.
          extraOpts = "--containerd=${containerdSocket}";
        };
        flannel.openFirewallPorts = false;
      };
      services.flannel.iface = thisNode.address;
      virtualisation.containerd.settings.grpc.address = containerdSocket;
      # For `ctr`, which loads images before the kubelet starts.
      systemd.services.kubelet.environment.CONTAINERD_ADDRESS = containerdSocket;

      # Upstream requests the common name as a host too. cfssl drops one like `system:kube-proxy`,
      # so certmgr reissues the certificate at every check and restarts the services that use it.
      # In `request`, the last definition of an attribute wins.
      services.certmgr.specs = lib.mapAttrs (_: certificate: {
        request = lib.mkAfter { inherit (certificate) hosts; };
      }) systemCertificates;

      networking.dhcpcd.denyInterfaces = [ "veth*" ];
      networking.firewall.extraCommands =
        openPortTo (nodeAddresses ++ [ podNetwork ]) "tcp" kubeletPort
        + openPortTo nodeAddresses "udp" flannelVxlanPort
        # A node routes for the LAN and for its Docker containers, but pods and services trust their peers.
        + dropOutsideTrafficTo clusterNetworks;
      # Otherwise the check of the reverse path accepts an unused pod address from the LAN.
      networking.localCommands = "ip route replace blackhole ${podNetwork}";
    })

    (mkIf (cfg.node.enable && isControlPlane) {
      services.kubernetes.apiserver = {
        advertiseAddress = thisNode.address;
        securePort = apiServerPort;
        # Otherwise an open watch delays every stop by 60 s.
        extraOpts = "--shutdown-send-retry-after=true";
        serviceAccountKeyFile = podTokenKey;
        serviceAccountSigningKeyFile = podTokenKey;
      };
      services.kubernetes.controllerManager.serviceAccountKeyFile = podTokenKey;
      # Upstream signs with a key that certmgr replaces, which revokes the token of every pod.
      systemd.services.kube-apiserver.preStart = ''
        if [ ! -s ${podTokenKey} ]; then
          umask 077
          ${lib.getExe pkgs.openssl} genrsa -out ${podTokenKey}.partial 2048
          mv ${podTokenKey}.partial ${podTokenKey}
        fi
      '';
      # Otherwise etcd stops first and the API server hangs until it is killed.
      systemd.services.kube-apiserver.after = [ "etcd.service" ];

      # IPv4 only: a home router may route inbound IPv6 from the internet.
      networking.firewall.extraCommands =
        openPortTo [ anyIpv4 ] "tcp" apiServerPort + openPortTo nodeAddresses "tcp" certificateIssuerPort;

      # These endpoints ignore the join token: `newcert` gives cluster-admin to any pod.
      services.cfssl.disable = "sign,newcert,newkey,init_ca,gencrl,scan,scaninfo,certinfo,bundle,certadd,/";

      # Upstream creates the issuer's own one-year certificate once and never replaces it.
      systemd.services.cfssl.preStart = lib.mkBefore ''
        openssl=${lib.getExe pkgs.openssl}
        if ! "$openssl" pkey -noout -in ${issuerDir}/cfssl-key.pem ||
          ! "$openssl" x509 -noout -checkend ${toString issuerRenewalSeconds} -in ${issuerDir}/cfssl.pem ||
          ! "$openssl" x509 -noout -checkhost ${controlPlaneName} -in ${issuerDir}/cfssl.pem; then
          rm -f ${issuerDir}/cfssl.pem ${issuerDir}/cfssl-key.pem
        fi
      '';
      # The default of 100 ms gives up after five quick failures.
      systemd.services.cfssl.serviceConfig.RestartSec = 10;
      systemd.services.cfssl-renewal = {
        description = "Restart cfssl so that it renews its own certificate";
        startAt = "weekly";
        serviceConfig.Type = "oneshot";
        script = "systemctl restart cfssl.service";
      };

      environment.systemPackages = [ printAdminKubeconfig ];
      security.sudo.extraRules = [
        {
          groups = [ "wheel" ];
          commands = [
            {
              command = "${config.system.path}/bin/${printAdminKubeconfig.name}";
              options = [ "NOPASSWD" ];
            }
          ];
        }
      ];
    })

    (mkIf cfg.vm.enable {
      assertions = [
        {
          assertion = (cfg.nodes.${cfg.vm.name} or { }).role or null == "worker";
          message = "myKubernetes.nodes must contain the virtual machine ${cfg.vm.name} as a worker.";
        }
      ];

      users.users.${vmUser} = {
        isSystemUser = true;
        group = vmUser;
      };
      users.groups.${vmUser} = { };

      networking.interfaces.${vmInterface} = {
        virtual = true;
        virtualType = "tap";
        virtualOwner = vmUser;
        ipv4.addresses = [
          {
            address = vmGateway;
            prefixLength = 32;
          }
        ];
        ipv4.routes = [
          {
            address = vmAddress;
            prefixLength = 32;
          }
        ];
      };
      boot.kernel.sysctl."net.ipv4.ip_forward" = lib.mkDefault 1;

      # A wireless interface cannot join a bridge, so this machine answers for the address of the VM.
      systemd.services.kubernetes-vm-uplink =
        let
          # The firewall of the VM only knows this machine by its address in the cluster.
          sourceRule = "POSTROUTING -t nat -o ${vmInterface} -s ${vmGateway} -j SNAT --to-source ${cfg.nodes.${nodeName}.address}";
        in
        {
          description = "Answer on the LAN for the Kubernetes VM";
          wantedBy = [ "multi-user.target" ];
          path = [
            pkgs.iproute2
            pkgs.iptables
          ];
          # The kernel forgets the address each time the interface goes down.
          script = ''
            ${lib.optionalString cfg.node.enable "iptables -w -I ${sourceRule}"}
            while true; do
              ip neigh replace proxy ${vmAddress} dev ${cfg.vm.uplink} || true
              sleep ${toString uplinkCheckSeconds}
            done
          '';
          postStop = ''
            ${lib.optionalString cfg.node.enable "iptables -w -D ${sourceRule} || true"}
            ip neigh delete proxy ${vmAddress} dev ${cfg.vm.uplink} || true
          '';
        };

      systemd.services.kubernetes-vm = {
        description = "Kubernetes worker ${cfg.vm.name}";
        wantedBy = [ "multi-user.target" ];
        requires = [ "${vmInterface}-netdev.service" ];
        after = [
          "${vmInterface}-netdev.service"
          "network.target"
        ];
        environment = {
          NIX_DISK_IMAGE = "${vmStateDir}/${cfg.vm.name}.qcow2";
          TMPDIR = vmStateDir;
          USE_TMPDIR = "1";
        };
        serviceConfig = {
          User = vmUser;
          StateDirectory = vmUser;
          StateDirectoryMode = "0700";
          WorkingDirectory = vmStateDir;
          LoadCredential = "${joinToken}:${cfg.vm.joinTokenFile}";
          ExecStart = lib.getExe vmSystem.config.system.build.vm;
          ExecStop = lib.getExe shutDownVm;
          TimeoutStopSec = 120;
          Restart = "always";
          RestartSec = 10;
        };
      };
    })

    (mkIf cfg.client.enable {
      environment.systemPackages = [
        pkgs.kubectl
        pkgs.kubernetes-helm
        pkgs.k9s
        fetchKubeconfig
      ];
      environment.sessionVariables.KUBECONFIG = "$HOME/.kube/config:${fetchedKubeconfig}";
    })
  ];
}
