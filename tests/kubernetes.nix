{ lib, pkgs, ... }:

let
  sshKeys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;
  greeting = "hello from the cluster";

  webImage = pkgs.dockerTools.buildImage {
    name = "web";
    tag = "test";
    copyToRoot = pkgs.buildEnv {
      name = "web-root";
      pathsToLink = [
        "/bin"
        "/www"
      ];
      paths = [
        pkgs.busybox
        (pkgs.writeTextDir "www/index.html" greeting)
      ];
    };
  };

  # As PID 1, a process without a handler ignores SIGTERM and delays shutdown.
  makePod = name: extraSpec: command: {
    apiVersion = "v1";
    kind = "Pod";
    metadata = {
      inherit name;
      labels.app = name;
    };
    spec = extraSpec // {
      containers = [
        {
          inherit name;
          command = [
            "sh"
            "-c"
            "trap 'exit 0' TERM; ${command}; while :; do sleep 1; done"
          ];
          image = "web:test";
          imagePullPolicy = "Never";
        }
      ];
    };
  };

  manifests = pkgs.writeText "manifests.json" (
    builtins.toJSON {
      apiVersion = "v1";
      kind = "List";
      items = [
        (makePod "web" { nodeName = "worker1"; } "httpd -h /www")
        (makePod "probe" { nodeName = "worker2"; } "true")
        {
          apiVersion = "v1";
          kind = "Service";
          metadata.name = "web";
          spec = {
            selector.app = "web";
            ports = [ { port = 80; } ];
          };
        }
        {
          apiVersion = "v1";
          kind = "Secret";
          type = "kubernetes.io/service-account-token";
          metadata = {
            name = "token";
            annotations."kubernetes.io/service-account.name" = "default";
          };
        }
      ];
    }
  );

  movablePod = makePod "movable" {
    # By default, a pod waits 5 minutes for its unreachable node before it moves.
    tolerations = [
      {
        key = "node.kubernetes.io/unreachable";
        operator = "Exists";
        effect = "NoExecute";
        tolerationSeconds = 5;
      }
    ];
  } "true";
  movableDeployment = pkgs.writeText "movable.json" (
    builtins.toJSON {
      apiVersion = "apps/v1";
      kind = "Deployment";
      metadata.name = "movable";
      spec = {
        selector.matchLabels.app = "movable";
        template = {
          inherit (movablePod) metadata spec;
        };
      };
    }
  );

  makeMachine =
    settings:
    { nodes, ... }:
    {
      imports = [ ../modules/kubernetes.nix ];
      myKubernetes = settings // {
        nodes = lib.genAttrs [ "control" "worker1" "worker2" ] (name: {
          address = nodes.${name}.networking.primaryIPAddress;
          role = if name == "control" then "controlPlane" else "worker";
        });
      };
      users.users.admin = {
        isNormalUser = true;
        extraGroups = [ "wheel" ];
        openssh.authorizedKeys.keys = [ sshKeys.snakeOilPublicKey ];
      };
    };

  clusterNode = {
    imports = [ (makeMachine { node.enable = true; }) ];
    networking.domain = "lan";
    services.openssh.enable = true;
    services.kubernetes.kubelet.seedDockerImages = [ webImage ];
    virtualisation = {
      cores = 2;
      memorySize = 2048;
      diskSize = 6144;
      docker.enable = true;
    };
  };
in
{
  name = "kubernetes";

  nodes = {
    control = clusterNode;
    worker1 = clusterNode;
    worker2 = clusterNode;
    client = makeMachine {
      client.enable = true;
      client.clusterName = "testlab";
    };
  };

  testScript = { nodes, ... }: ''
    import shlex
    import time

    API_SERVER_PORT = ${toString nodes.control.services.kubernetes.apiserver.securePort}
    ISSUER_PORT = ${toString nodes.control.services.cfssl.port}
    KUBELET_PORT = ${toString nodes.control.services.kubernetes.kubelet.port}
    FLANNEL_PORT = 8472
    ISSUER = f"https://${nodes.control.networking.primaryIPAddress}:{ISSUER_PORT}/api/v1/cfssl"
    ISSUER_CERTIFICATE = "${nodes.control.services.cfssl.tlsCert}"
    ISSUER_KEY = "${nodes.control.services.cfssl.tlsKey}"
    API_SERVER_IPV6 = "${nodes.control.networking.primaryIPv6Address}"
    WORKERS = [worker1, worker2]
    WORKER1_ADDRESS = "${nodes.worker1.networking.primaryIPAddress}"
    WORKER2_ADDRESS = "${nodes.worker2.networking.primaryIPAddress}"
    CLIENT_ADDRESS = "${nodes.client.networking.primaryIPAddress}"
    UNUSED_POD_ADDRESS = "10.1.200.1"
    SHUTDOWN_LIMIT_SECONDS = 45
    WAIT_LIMIT_SECONDS = 300
    POD_NETWORK = "${nodes.control.services.kubernetes.clusterCidr}"
    SERVICE_NETWORK = "${nodes.control.services.kubernetes.apiserver.serviceClusterIpRange}"
    SECRETS = "${nodes.control.services.kubernetes.secretsPath}"
    TOKEN = f"{SECRETS}/apitoken.secret"
    FETCH_PAGE = "kubectl exec probe -- wget -T 5 -qO- http://web.default.svc.cluster.local"
    NO_SCHEDULE_TAINTS = '{.spec.taints[?(@.effect=="NoSchedule")].key}'
    READY_PODS = r'{range .items[?(@.spec.nodeName=="%s")]}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}'
    NODE_STATUS = '{.status.nodeInfo.bootID} {.status.conditions[?(@.type=="Ready")].status}'


    def as_admin(command: str) -> str:
        return f"su -l admin -c {shlex.quote(command)}"


    def post_from_pod(endpoint: str, body: str) -> str:
        return as_admin(
            "kubectl exec probe -- wget --no-check-certificate -T 5 -qO- "
            f"--post-data {shlex.quote(body)} {ISSUER}/{endpoint}"
        )


    def wait_for_cluster() -> None:
        for node in [control, *WORKERS]:
            # A node that was shut down stays `Ready` for a while.
            boot_id = node.succeed("cat /proc/sys/kernel/random/boot_id").strip()
            client.wait_until_succeeds(
                as_admin(f"kubectl get node {node.name} -o jsonpath={shlex.quote(NODE_STATUS)}")
                + f" | grep -x '{boot_id} True'",
                timeout=WAIT_LIMIT_SECONDS,
            )
        client.wait_until_succeeds(
            as_admin(FETCH_PAGE) + " | grep '${greeting}'", timeout=WAIT_LIMIT_SECONDS
        )


    def run_new_pod(name: str) -> None:
        client.succeed(
            as_admin(f"kubectl run {name} --image=web:test --restart=Never -- true"),
            as_admin(f"kubectl wait pod/{name} --for=jsonpath={{.status.phase}}=Succeeded --timeout={WAIT_LIMIT_SECONDS}s"),
        )


    def wait_for_movable_pod(node: str) -> None:
        client.wait_until_succeeds(
            as_admin(f"kubectl get pods -l app=movable -o jsonpath={shlex.quote(READY_PODS % node)}")
            + " | grep -x True",
            timeout=WAIT_LIMIT_SECONDS,
        )


    start_all()

    with subtest("Workers join with the token of the control plane"):
        control.wait_for_file(TOKEN, timeout=WAIT_LIMIT_SECONDS)
        control.wait_for_open_port(API_SERVER_PORT, timeout=WAIT_LIMIT_SECONDS)
        token = control.succeed(f"cat {TOKEN}").strip()
        for worker in WORKERS:
            worker.wait_for_unit("multi-user.target", timeout=WAIT_LIMIT_SECONDS)
            # The join script needs the authority, which the worker fetches after it creates the token.
            worker.wait_until_succeeds(f"test -s {SECRETS}/ca.pem", timeout=WAIT_LIMIT_SECONDS)
            worker.succeed(f"echo {token} | nixos-kubernetes-node-join")

    with subtest("An administrator gets cluster access over SSH"):
        client.wait_for_unit("multi-user.target", timeout=WAIT_LIMIT_SECONDS)
        client.succeed(
            as_admin("install -Dm600 ${sshKeys.snakeOilPrivateKey} ~/.ssh/id_ecdsa"),
            as_admin("echo StrictHostKeyChecking=accept-new > ~/.ssh/config"),
            as_admin("kubectl config set-context other --cluster=other"),
            as_admin("kubectl config set-credentials testlab --token=expired"),
        )
        client.wait_until_succeeds(as_admin("fetch-kubeconfig"), timeout=WAIT_LIMIT_SECONDS)
        client.succeed(
            as_admin("kubectl config current-context") + " | grep -x testlab",
            as_admin("kubectl config get-contexts other"),
        )

    with subtest("Pods reach a service on another worker by name"):
        client.wait_until_succeeds(
            as_admin("kubectl apply -f ${manifests}"), timeout=WAIT_LIMIT_SECONDS
        )
        wait_for_cluster()

    with subtest("The control plane runs no workload"):
        client.succeed(
            as_admin("kubectl get node control -o jsonpath={.spec.taints}")
            + " | grep NoSchedule"
        )

    with subtest("Pods cannot get a certificate without the join token"):
        client.succeed(post_from_pod("info", "{}"))
        client.fail(
            post_from_pod(
                "newcert",
                '{"request": {"CN": "pod", "hosts": ["pod"], "names": [{"O": "system:masters"}],'
                ' "key": {"algo": "rsa", "size": 2048}}}',
            )
        )

    with subtest("A valid certificate is not reissued"):
        for node in [control, *WORKERS]:
            checksums = node.succeed(f"md5sum {SECRETS}/*.pem")
            node.succeed("systemctl restart certmgr")
            node.wait_until_succeeds(
                "journalctl _SYSTEMD_INVOCATION_ID=$(systemctl show certmgr -P InvocationID)"
                f" | grep -c 'Next check' | grep -x $(ls {SECRETS}/*-key.pem | wc -l)",
                timeout=WAIT_LIMIT_SECONDS,
            )
            t.assertEqual(checksums, node.succeed(f"md5sum {SECRETS}/*.pem"))

    with subtest("The certificate issuer replaces its own certificate"):
        openssl = "${lib.getExe pkgs.openssl}"
        certify = (
            f"{openssl} req -x509 -newkey rsa:2048 -nodes"
            f" -keyout {ISSUER_KEY} -out {ISSUER_CERTIFICATE}"
        )
        control.succeed("systemctl is-active cfssl-renewal.timer")
        for damage in [
            f"{certify} -subj /CN=control -days 30",
            f"{certify} -subj /CN=former-name -days 365",
            f"rm {ISSUER_KEY}",
        ]:
            control.succeed(
                damage,
                "systemctl start cfssl-renewal.service",
                f"{openssl} x509 -noout -checkend $((90 * 86400)) -in {ISSUER_CERTIFICATE}",
                f"{openssl} x509 -noout -checkhost control -in {ISSUER_CERTIFICATE}",
            )
            control.wait_for_open_port(ISSUER_PORT, timeout=WAIT_LIMIT_SECONDS)

    with subtest("The certificate issuer outlasts a disk that refuses writes"):
        control.succeed(f"rm {ISSUER_KEY}", "chattr +i ${nodes.control.services.cfssl.dataDir}")
        control.execute("systemctl restart cfssl")
        control.succeed("sleep 5", "chattr -i ${nodes.control.services.cfssl.dataDir}")
        control.wait_for_open_port(ISSUER_PORT, timeout=45)

    with subtest("Only the API server is reachable from outside the cluster"):
        client.succeed(f"nc -z -w 5 control {API_SERVER_PORT}")
        client.fail(f"nc -z -w 5 {API_SERVER_IPV6} {API_SERVER_PORT}")
        client.fail(f"nc -z -w 5 control {ISSUER_PORT}")
        client.fail(f"nc -z -w 5 control {KUBELET_PORT}")
        client.fail(f"nc -z -w 5 worker1 {KUBELET_PORT}")
        for node in [control, *WORKERS]:
            node.fail(
                f"iptables -S nixos-fw | grep -- '--dport {FLANNEL_PORT}' | grep -v -- ' -s '"
            )
        for resource, network in [
            ("pod web -o jsonpath={.status.podIP}", POD_NETWORK),
            ("service web -o jsonpath={.spec.clusterIP}", SERVICE_NETWORK),
        ]:
            address = client.succeed(as_admin(f"kubectl get {resource}"))
            client.succeed(f"ip route add {network} via {WORKER1_ADDRESS}")
            client.fail(f"nc -z -w 5 {address} 80")
        # Even the router of the LAN cannot forge the address of a pod.
        worker1.succeed(f"ip route add default via {CLIENT_ADDRESS}")
        client.succeed(f"ip address add {UNUSED_POD_ADDRESS} dev lo")
        client.fail(f"nc -z -w 5 -s {UNUSED_POD_ADDRESS} {address} 80")
        worker1.succeed(f"ip route delete default via {CLIENT_ADDRESS}")

    with subtest("A pod reaches the kubelet of its node"):
        client.succeed(
            as_admin(f"kubectl exec probe -- nc -z -w 5 {WORKER2_ADDRESS} {KUBELET_PORT}")
        )

    with subtest("The kubelet reports the metrics of a container by name"):
        client.wait_until_succeeds(
            as_admin("kubectl get --raw /api/v1/nodes/worker1/proxy/metrics/cadvisor")
            + " | grep 'container=\"web\"'",
            timeout=WAIT_LIMIT_SECONDS,
        )

    with subtest("Docker keeps its own containerd, which holds its images"):
        worker1.succeed(
            "systemctl restart docker",
            "docker info -f '{{.Containerd.Address}}' | grep -v ^/run/containerd/",
        )

    with subtest("A deployment runs on the worker about to stop"):
        client.succeed(
            as_admin("kubectl cordon worker2"),
            as_admin("kubectl apply -f ${movableDeployment}"),
        )
        wait_for_movable_pod("worker1")
        client.succeed(as_admin("kubectl uncordon worker2"))

    with subtest("The cluster schedules new pods while a worker is down"):
        worker1.shutdown()
        # Until then, the scheduler may still give pods to the stopped worker.
        client.wait_until_succeeds(
            as_admin(f"kubectl get node worker1 -o jsonpath={shlex.quote(NO_SCHEDULE_TAINTS)}")
            + " | grep unreachable",
            timeout=WAIT_LIMIT_SECONDS,
        )
        run_new_pod("during-restart")

    with subtest("The pod of a stopped worker moves to another one"):
        wait_for_movable_pod("worker2")

    with subtest("The cluster survives the restart of a worker"):
        worker1.start()
        wait_for_cluster()

    with subtest("The cluster recovers from a full power cycle"):
        account_token = client.succeed(
            as_admin("kubectl get secret token -o jsonpath={.data.token}") + " | base64 -d"
        )
        # Makes certmgr replace this key at its next start, as a renewal does.
        control.succeed(f"rm {SECRETS}/service-account.pem {SECRETS}/service-account-key.pem")
        # The API server waits neither for its open watches nor for an etcd that stopped first.
        shutdown_start = time.monotonic()
        control.shutdown()
        t.assertLess(time.monotonic() - shutdown_start, SHUTDOWN_LIMIT_SECONDS)
        for worker in WORKERS:
            worker.shutdown()
        for node in [control, *WORKERS]:
            node.start()
        wait_for_cluster()
        control.wait_for_file(f"{SECRETS}/service-account-key.pem", timeout=WAIT_LIMIT_SECONDS)
        client.wait_until_succeeds(
            f"curl -kfsS -H 'Authorization: Bearer {account_token}' https://control:{API_SERVER_PORT}/api",
            timeout=180,
        )

    with subtest("The recovered cluster schedules new pods"):
        run_new_pod("after-power-cycle")
  '';
}
