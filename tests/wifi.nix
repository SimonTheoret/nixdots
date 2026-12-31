# Connects `myWireless` to a simulated access point, with a password that sops decrypts.
{ inputs, pkgs }:

let
  inherit (inputs.nixpkgs) lib;
  ssid = "NOKIA-FE90";
  password = "correct horse battery staple";
in
lib.nixos.runTest {
  name = "wifi";
  hostPkgs = pkgs;

  node.specialArgs = {
    inherit inputs;
    userName = "tester";
    hostName = "machine";
  };

  nodes.machine = {
    imports = [
      ../modules/wireless.nix
      (import ./fake-secrets.nix { wifi_password = password; })
    ];

    myWireless.enable = true;
    networking.wireless = {
      # Overrides qemu-vm.nix, which disables Wi-Fi.
      enable = lib.mkOverride 0 true;
      interfaces = [ "wlan1" ];
    };

    users.users.tester.isNormalUser = true;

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
