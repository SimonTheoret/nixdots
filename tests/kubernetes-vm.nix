# Boots a virtual machine that joins the cluster of its host as its only worker.
{ lib, pkgs, ... }:

let
  joinTokenFile = "/run/join-token";
  vmAddress = "192.168.1.100";
in
{
  name = "kubernetes-vm";

  nodes = {
    control =
      { nodes, ... }:
      {
        imports = [ ../modules/kubernetes.nix ];
        myKubernetes = {
          nodes = {
            control = {
              address = nodes.control.networking.primaryIPAddress;
              role = "controlPlane";
            };
            control-vm = {
              address = vmAddress;
              role = "worker";
            };
          };
          node.enable = true;
          vm = {
            enable = true;
            uplink = "eth1";
            inherit joinTokenFile;
          };
        };
        environment.systemPackages = [ pkgs.kubectl ];
        networking.domain = "lan";
        # Promises the 6 GiB of the virtual machine, which uses much less.
        boot.kernel.sysctl."vm.overcommit_memory" = 1;
        virtualisation = {
          # As on the real hosts.
          docker.enable = true;
          cores = 4;
          memorySize = 7168;
          diskSize = 12288;
          qemu.options = [ "-cpu host" ];
        };
      };
    neighbour = { };
  };

  testScript = { nodes, ... }: ''
    WAIT_LIMIT_SECONDS = 300
    TOKEN = "${nodes.control.services.cfssl.dataDir}/apitoken.secret"
    KUBECTL = "kubectl --kubeconfig /etc/kubernetes/cluster-admin.kubeconfig"
    NODE_STATUS = '{.status.nodeInfo.bootID} {.status.conditions[?(@.type=="Ready")].status}'
    NODE_CAPACITY = "{.status.capacity.cpu} {.status.capacity.memory} {.status.capacity.ephemeral-storage}"
    PING = "ping -c 1 -W 2 ${vmAddress}"
    KIB_PER_GB = 10**9 / 1024
    KIB_PER_GIB = 2**20


    def wait_for_worker(former_boot: str) -> str:
        """Returns the identifier of the current boot of the worker."""
        command = f"{KUBECTL} get node control-vm -o jsonpath='{NODE_STATUS}'"
        control.wait_until_succeeds(
            f"{command} | grep True | grep -v '^{former_boot} '", timeout=WAIT_LIMIT_SECONDS
        )
        return control.succeed(command).split()[0]


    def wait_for_dns() -> None:
        # The control plane runs no workload, so the answer comes from the virtual machine.
        control.wait_until_succeeds(
            "${lib.getExe pkgs.dig} +time=2 +tries=1 @${nodes.control.services.kubernetes.addons.dns.clusterIp}"
            " kubernetes.default.svc.cluster.local | grep NOERROR",
            timeout=WAIT_LIMIT_SECONDS,
        )


    start_all()
    control.wait_until_succeeds(f"test -s {TOKEN}", timeout=WAIT_LIMIT_SECONDS)
    control.succeed(f"cp {TOKEN} ${joinTokenFile}")

    with subtest("The virtual machine joins the cluster"):
        first_boot = wait_for_worker(former_boot="none")

    with subtest("The virtual machine has the resources of a worker"):
        cpus, memory, disk = control.succeed(
            f"{KUBECTL} get node control-vm -o jsonpath='{NODE_CAPACITY}'"
        ).split()
        t.assertEqual("6", cpus)
        # The kernel and the file system keep a part for themselves.
        t.assertAlmostEqual(6 * KIB_PER_GIB, int(memory.removesuffix("Ki")), delta=0.5 * KIB_PER_GIB)
        t.assertLessEqual(int(disk.removesuffix("Ki")), 100 * KIB_PER_GB)
        t.assertGreater(int(disk.removesuffix("Ki")), 90 * KIB_PER_GB)

    with subtest("The cluster reaches the pods and the kubelet of the virtual machine"):
        wait_for_dns()
        control.succeed(f"{KUBECTL} -n kube-system logs deployment/coredns | grep CoreDNS")

    with subtest("The LAN reaches the virtual machine, also after the network goes down"):
        neighbour.wait_until_succeeds(PING, timeout=WAIT_LIMIT_SECONDS)
        control.succeed("ip link set eth1 down")
        neighbour.fail(PING)
        control.succeed("ip link set eth1 up")
        neighbour.wait_until_succeeds(PING, timeout=WAIT_LIMIT_SECONDS)

    with subtest("The virtual machine shuts down cleanly and joins again"):
        control.succeed("systemctl stop kubernetes-vm")
        control.succeed("journalctl --all -u kubernetes-vm | grep 'reboot: Power down'")
        control.succeed("systemctl start kubernetes-vm")
        wait_for_worker(former_boot=first_boot)
        wait_for_dns()

    with subtest("The virtual machine shuts down cleanly while it boots"):
        control.succeed("systemctl restart kubernetes-vm", "sleep 3", "systemctl stop kubernetes-vm")
        control.succeed("systemctl show -p Result kubernetes-vm | grep -x Result=success")
  '';
}
