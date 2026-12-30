# Unit tests of the `my*` options, on a machine that sets nothing else.
{ inputs, pkgs }:

let
  inherit (pkgs) lib;
  json = pkgs.formats.json { };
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
      networks = lib.attrNames config.networking.wireless.networks;
      secrets = lib.attrNames config.sops.secrets;
      restarted = lib.concatMap (file: file.restartUnits) (lib.attrValues config.sops.templates);
    };

  declarativeWifi = evaluate { myWireless.enable = true; };

  cases = {
    wifiDisabled = {
      expr = giveWifi { enable = false; };
      expected = {
        networkManager = false;
        networks = [ ];
        secrets = [ ];
        restarted = [ ];
      };
    };
    wifiImperative = {
      expr = giveWifi {
        enable = true;
        style = "imperative";
      };
      expected = {
        networkManager = true;
        networks = [ ];
        secrets = [ ];
        restarted = [ ];
      };
    };
    wifiDeclarative = {
      expr = giveWifi { enable = true; };
      expected = {
        networkManager = false;
        networks = [ "NOKIA-FE90" ];
        secrets = [ "wifi_password" ];
        restarted = [ "wpa_supplicant.service" ];
      };
    };
    # The Nix store is world-readable: only a reference to the password may reach it.
    wifiPasswordStaysOutOfStore = {
      expr = lib.mapAttrsToList (_: network: {
        inherit (network) psk pskRaw;
      }) declarativeWifi.networking.wireless.networks;
      expected = [
        {
          psk = null;
          pskRaw = "ext:wifi_password";
        }
      ];
    };

    lazydockerInstalledIffDockerIs = {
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
  actual = json.generate "actual" (lib.mapAttrs (_: case: case.expr) cases);
  expected = json.generate "expected" (lib.mapAttrs (_: case: case.expected) cases);
}
