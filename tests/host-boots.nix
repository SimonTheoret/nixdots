# Boots the configuration of every host with fake secrets, and checks that no system unit fails.
{
  nixpkgs,
  pkgs,
  nixosConfigurations,
}:

let
  inherit (nixpkgs) lib;

  makeBootTest =
    host: system:
    let
      # Each secret contains its own name.
      secrets = lib.mapAttrs (name: _: name) system.config.sops.secrets;
    in
    lib.nixos.runTest {
      name = "boot-${host}";
      hostPkgs = pkgs;
      node.specialArgs = system._module.specialArgs;

      nodes.machine = {
        imports = system._module.args.modules ++ [ (import ./fake-secrets.nix secrets) ];

        # The VM has neither an Nvidia GPU nor an EFI partition.
        myNvidia.enable = lib.mkForce false;
        hardware.system76.firmware-daemon.enable = lib.mkForce false;
        # Overrides qemu-vm.nix, which disables Wi-Fi.
        networking.wireless.enable = lib.mkOverride 0 system.config.networking.wireless.enable;
        boot.kernelModules = [ "mac80211_hwsim" ];
        virtualisation = {
          cores = 2;
          memorySize = 3072;
        };
      };

      testScript = { nodes, ... }: ''
        import json

        WAIT_LIMIT_SECONDS = 300
        SECRETS = json.loads('${
          builtins.toJSON (lib.mapAttrs (_: secret: secret.path) nodes.machine.sops.secrets)
        }')

        machine.wait_for_unit("default.target", timeout=WAIT_LIMIT_SECONDS)

        with subtest("sops decrypts every secret"):
            for name, path in SECRETS.items():
                t.assertEqual(name, machine.succeed(f"cat {path}"))

        with subtest("No system unit fails"):
            _, state = machine.execute(
                "systemctl is-system-running --wait", timeout=WAIT_LIMIT_SECONDS
            )
            broken = machine.succeed(
                "systemctl list-units --state=failed,auto-restart --plain --no-legend"
            )
            t.assertEqual("", broken)
            t.assertEqual("running", state.strip())
      '';
    };
in
pkgs.linkFarm "host-boots" (lib.mapAttrs makeBootTest nixosConfigurations)
