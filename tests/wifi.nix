# Connects `myWireless` to a simulated access point, with a password that sops decrypts.
{ inputs, pkgs }:

let
  inherit (inputs.nixpkgs) lib;
  ssid = "NOKIA-FE90";
  password = "correct horse battery staple";

  # The real secrets need the key of the user.
  secrets =
    pkgs.runCommand "test-secrets"
      {
        nativeBuildInputs = [
          pkgs.age
          pkgs.sops
        ];
      }
      ''
        mkdir $out
        age-keygen -o $out/key.txt
        echo 'wifi_password: ${password}' >plain.yaml
        sops encrypt --age "$(age-keygen -y $out/key.txt)" plain.yaml >$out/secrets.yaml
      '';
in
lib.nixos.runTest {
  name = "wifi";
  hostPkgs = pkgs;

  node.specialArgs = {
    inherit inputs;
    userName = "tester";
    hostName = "machine";
  };

  nodes.machine =
    { config, ... }:
    {
      imports = [ ../modules/wireless.nix ];

      myWireless.enable = true;
      networking.wireless = {
        # Overrides qemu-vm.nix, which disables Wi-Fi.
        enable = lib.mkOverride 0 true;
        interfaces = [ "wlan1" ];
      };

      users.users.tester.isNormalUser = true;
      sops = {
        defaultSopsFile = lib.mkForce "${secrets}/secrets.yaml";
        # Otherwise the evaluation has to build the file.
        validateSopsFiles = false;
      };
      system.activationScripts = {
        installAgeKey = "install -Dm600 ${secrets}/key.txt ${config.sops.age.keyFile}";
        setupSecrets.deps = [ "installAgeKey" ];
      };

      # Creates `wlan0` and `wlan1`, which hear each other.
      boot.kernelModules = [ "mac80211_hwsim" ];
      services.hostapd = {
        enable = true;
        radios.wlan0 = {
          channel = 6;
          countryCode = "US";
          networks.wlan0 = {
            inherit ssid;
            authentication = {
              mode = "wpa2-sha1";
              wpaPassword = password;
            };
          };
        };
      };
    };

  testScript = ''
    # The access point only authorizes a station that proves it knows the password.
    machine.wait_until_succeeds(
        "${lib.getExe pkgs.iw} dev wlan0 station dump | grep 'authorized:.*yes'", timeout=300
    )
  '';
}
