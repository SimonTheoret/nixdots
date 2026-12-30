# Boots a home server: Gitea is reachable, and the age key gives it access to the Wi-Fi.
{ lib, pkgs, ... }:

let
  password = "correct horse";
  giteaPort = 3000;
  accessPoint = "wlan0";
  station = "wlan1";

  encrypted =
    pkgs.runCommand "encrypted"
      {
        nativeBuildInputs = [
          pkgs.age
          pkgs.sops
        ];
      }
      ''
        mkdir $out
        age-keygen -o $out/keys.txt
        echo "wifi_password: ${password}" > secrets.yaml
        sops encrypt --age "$(age-keygen -y $out/keys.txt)" secrets.yaml > $out/secrets.yaml
      '';
in
{
  name = "server";

  nodes.server =
    { ... }:
    {
      imports = [
        ../modules/lab.nix
        ../modules/nvidia.nix
        ../modules/virtualization.nix
        ../modules/wireless.nix
      ];
      myLab = {
        enable = true;
        gitea = true;
      };
      myVirtualisation.enable = true;
      myWireless.enable = true;

      users.users.simon.isNormalUser = true;
      sops = {
        defaultSopsFile = lib.mkForce "${encrypted}/secrets.yaml";
        validateSopsFiles = false; # The file is only known once built.
      };
      # Simulates two radios: the access point's and the server's.
      boot.kernelModules = [ "mac80211_hwsim" ];
      services.hostapd = {
        enable = true;
        radios.${accessPoint} = {
          channel = 6;
          networks.${accessPoint} = {
            ssid = "NOKIA-FE90";
            authentication = {
              mode = "wpa2-sha1";
              wpaPassword = password;
            };
          };
        };
      };
      networking.wireless = {
        enable = lib.mkOverride 5 true; # qemu-vm.nix disables it with priority 10.
        interfaces = [ station ];
      };
      virtualisation.memorySize = 2048;
    };

  nodes.client = { };

  testScript =
    { nodes, ... }:
    let
      inherit (nodes.server) sops;
      wifiFile = nodes.server.networking.wireless.secretsFile;
    in
    ''
      start_all()

      with subtest("Gitea is reachable from the network"):
          server.wait_for_unit("gitea.service")
          client.wait_until_succeeds("curl --fail http://server:${toString giteaPort}/api/healthz", timeout=120)

      with subtest("The Wi-Fi password is absent without the age key"):
          server.fail("test -e ${wifiFile}")

      with subtest("The Wi-Fi password is decrypted for wpa_supplicant only"):
          server.succeed(
              "install -D ${encrypted}/keys.txt ${sops.age.keyFile}",
              "/run/current-system/activate",
          )
          server.succeed("grep -x 'wifi_password=${password}' ${wifiFile}")
          t.assertEqual(
              server.succeed("stat -Lc '%U %a' ${wifiFile}").strip(),
              "wpa_supplicant 400",
          )

      with subtest("The server joins the Wi-Fi network"):
          server.wait_for_unit("hostapd.service")
          server.succeed("systemctl restart wpa_supplicant-${station}.service")
          server.wait_until_succeeds("${lib.getExe pkgs.iw} dev ${accessPoint} station dump | grep 'authorized:.*yes'", timeout=60)
    '';
}
