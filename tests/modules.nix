# Unit tests of the `my*` options, on a machine that sets nothing else.
{ inputs, pkgs }:

let
  inherit (pkgs) lib;
  userName = "simon";
  modulesDir = ../modules;
  moduleFiles = lib.attrNames (builtins.readDir modulesDir);

  evaluate =
    settings:
    (inputs.nixpkgs.lib.nixosSystem {
      specialArgs = {
        inherit inputs userName;
        hostName = "machine";
        pkgsUnstable = import inputs.nixpkgs-unstable {
          system = "x86_64-linux";
          config.allowUnfree = true;
        };
      };
      modules = map (file: modulesDir + "/${file}") moduleFiles ++ [
        settings
        {
          nixpkgs.hostPlatform = "x86_64-linux";
          users.users.${userName}.isNormalUser = true;
        }
      ];
    }).config;

  hasPackage = name: config: lib.elem name (map lib.getName config.environment.systemPackages);

  giveWifi =
    settings:
    let
      config = evaluate { myWireless = settings; };
    in
    {
      networkManager = config.networking.networkmanager.enable;
      hasNetwork = config.networking.wireless.networks ? "NOKIA-FE90";
      hasPassword = config.sops.secrets ? wifi_password;
      isRestartedOnChange = lib.any (file: lib.elem "wpa_supplicant.service" file.restartUnits) (
        lib.attrValues config.sops.templates
      );
    };

  declarativeWifi = evaluate { myWireless.enable = true; };

  cases = {
    testWifiDisabled = {
      expr = giveWifi { enable = false; };
      expected = {
        networkManager = false;
        hasNetwork = false;
        hasPassword = false;
        isRestartedOnChange = false;
      };
    };
    testWifiImperative = {
      expr = giveWifi {
        enable = true;
        style = "imperative";
      };
      expected = {
        networkManager = true;
        hasNetwork = false;
        hasPassword = false;
        isRestartedOnChange = false;
      };
    };
    testWifiDeclarative = {
      expr = giveWifi { enable = true; };
      expected = {
        networkManager = false;
        hasNetwork = true;
        hasPassword = true;
        isRestartedOnChange = true;
      };
    };
    # The Nix store is world-readable: only references to passwords may reach it.
    testWifiPasswordsStayOutOfStore = {
      expr = lib.filterAttrs (
        _: network: network.psk != null || !(network.pskRaw == null || lib.hasPrefix "ext:" network.pskRaw)
      ) declarativeWifi.networking.wireless.networks;
      expected = { };
    };

    testLazydockerInstalledIffDockerIs = {
      expr =
        map
          (
            enable:
            hasPackage "lazydocker" (evaluate {
              myVirtualisation = { inherit enable; };
            })
          )
          [
            true
            false
          ];
      expected = [
        true
        false
      ];
    };
  };
in
pkgs.testers.testEqualContents {
  assertion = "the options of the modules have the expected effects";
  actual = pkgs.writeText "failures" (lib.generators.toPretty { } (lib.runTests cases));
  expected = pkgs.writeText "no-failure" "[ ]";
}
