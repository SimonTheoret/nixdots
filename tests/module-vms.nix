# Runs the `my*` modules in a VM and checks that their programs work.
{ inputs, pkgs }:

let
  inherit (inputs.nixpkgs) lib;
  userName = "tester";
  password = "test";
  modulesDir = ../modules;
in
lib.nixos.runTest {
  name = "module-vms";
  enableOCR = true;
  hostPkgs = pkgs;

  node.specialArgs = {
    inherit inputs userName;
    hostName = "machine";
    pkgsUnstable = import inputs.nixpkgs-unstable {
      system = "x86_64-linux";
      config.allowUnfree = true;
    };
  };

  nodes.machine = {
    imports = map (file: modulesDir + "/${file}") (lib.attrNames (builtins.readDir modulesDir));

    myAudio.enable = true;
    myBluetooth.enable = true;
    myCommons.enableSyncthing = true;
    myLab = {
      enable = true;
      tailscale = true;
    };
    myUi = {
      enable = true;
      niri = true;
    };
    myVirtualisation.enable = true;

    users.users.${userName} = {
      isNormalUser = true;
      inherit password;
    };

    # BlueZ only starts with the Bluetooth support of the kernel, which hardware usually loads.
    boot.kernelModules = [ "bluetooth" ];
    virtualisation = {
      cores = 4;
      memorySize = 4096;
      # Niri needs a GPU.
      qemu.options = [
        "-vga none"
        "-device virtio-gpu-pci"
        "-audiodev none,id=sound"
        "-device intel-hda"
        "-device hda-output,audiodev=sound"
      ];
    };
  };

  testScript = { nodes, ... }: ''
    WAIT_LIMIT_SECONDS = 300
    KEYS = "/tmp/keys"


    def give_user_command(command: str) -> str:
        return (
            "systemd-run --user --machine=${userName}@ --wait --pipe --collect --quiet"
            f" /run/current-system/sw/bin/{command}"
        )


    def check_no_unit_failed(manager: str) -> None:
        failed = machine.succeed(f"systemctl {manager} --failed --plain --no-legend")
        t.assertEqual("", failed)


    machine.wait_for_unit("multi-user.target", timeout=WAIT_LIMIT_SECONDS)
    user_id = machine.succeed("id -u ${userName}").strip()

    with subtest("No unit of the greeter failed"):
        machine.wait_for_text("Welcome back", timeout=WAIT_LIMIT_SECONDS)
        # Rootless Docker is the last unit of a user manager.
        machine.wait_until_succeeds(
            "systemctl --user --machine=greeter@ is-active default.target",
            timeout=WAIT_LIMIT_SECONDS,
        )
        check_no_unit_failed("--user --machine=greeter@")

    with subtest("The greeter opens a Niri session with Waybar"):
        # The greeter has no session to suggest at the first login: choose it in the third field.
        for key in ["tab", "tab", "tab", "spc", "down", "ret"]:
            machine.send_key(key)
        machine.wait_for_text("Niri", timeout=WAIT_LIMIT_SECONDS)
        for key in ["tab", "tab", "ret"]:
            machine.send_key(key)
        machine.wait_for_text("Password", timeout=WAIT_LIMIT_SECONDS)
        machine.send_chars("${password}\n")
        for unit in ["niri", "waybar"]:
            # `wait_for_unit` fails on a unit that nothing has started yet.
            machine.wait_until_succeeds(
                f"systemctl --user --machine=${userName}@ is-active {unit}",
                timeout=WAIT_LIMIT_SECONDS,
            )

    with subtest("PipeWire plays to the sound card"):
        machine.wait_until_succeeds(
            give_user_command("pamixer --list-sinks") + " | grep alsa_output", timeout=WAIT_LIMIT_SECONDS
        )

    with subtest("Bluetooth starts"):
        machine.succeed("systemctl start bluetooth", "systemctl is-active bluetooth")

    with subtest("Docker, rootless Docker and Podman answer"):
        machine.wait_for_unit("docker.service", "${userName}", timeout=WAIT_LIMIT_SECONDS)
        machine.succeed(
            "docker info",
            give_user_command(f"docker --host unix:///run/user/{user_id}/docker.sock info"),
            "podman info",
        )

    with subtest("Tailscale waits for a login"):
        machine.wait_until_succeeds(
            "tailscale status --json | grep NeedsLogin", timeout=WAIT_LIMIT_SECONDS
        )

    with subtest("Syncthing serves its interface"):
        machine.wait_until_succeeds(
            "curl -fsS ${nodes.machine.services.syncthing.guiAddress}", timeout=WAIT_LIMIT_SECONDS
        )

    with subtest("AltGr and E become AltGr and the apostrophe"):
        machine.succeed(f"stdbuf -oL ${lib.getExe pkgs.keyd} monitor >{KEYS} 2>&1 &")
        machine.wait_until_succeeds(f"grep 'keyd virtual keyboard' {KEYS}", timeout=WAIT_LIMIT_SECONDS)
        machine.send_key("alt_r-e")
        machine.wait_until_succeeds(f"grep \"' down\" {KEYS}", timeout=WAIT_LIMIT_SECONDS)
        machine.succeed(f"grep -B1 \"' down\" {KEYS} | grep 'rightalt down'")

    with subtest("No unit failed"):
        for manager in ["--system", "--user --machine=${userName}@"]:
            check_no_unit_failed(manager)
        restarts = machine.succeed(
            "systemctl --user --machine=${userName}@ show waybar -P NRestarts"
        )
        t.assertEqual("0", restarts.strip())
  '';
}
