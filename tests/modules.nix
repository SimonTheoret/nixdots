# Unit tests of the `my*` options, on a machine that sets nothing else.
{ inputs, pkgs }:

let
  inherit (pkgs) lib;
  modulesDir = ../modules;
  runnerFile = "giteaRunner.nix"; # Takes arguments before being a module.
  moduleFiles = lib.remove runnerFile (lib.attrNames (builtins.readDir modulesDir));

  evaluateWith =
    extraModules: settings:
    (inputs.nixpkgs.lib.nixosSystem {
      specialArgs = {
        inherit inputs;
        userName = "simon";
        hostName = "machine";
        pkgsUnstable = import inputs.nixpkgs-unstable {
          system = "x86_64-linux";
          config.allowUnfree = true;
        };
      };
      modules =
        map (file: modulesDir + "/${file}") moduleFiles
        ++ extraModules
        ++ [
          settings
          {
            nixpkgs.hostPlatform = "x86_64-linux";
            users.users.simon.isNormalUser = true;
          }
        ];
    }).config;
  evaluate = evaluateWith [ ];

  hasPackage = name: config: lib.elem name (map lib.getName config.environment.systemPackages);

  giveDesktop =
    desktop:
    let
      config = evaluate {
        myEmacs.enable = true;
        myUi = {
          enable = true;
          ${desktop} = true;
        };
      };
    in
    {
      session = config.services.displayManager.defaultSession;
      sddm = config.services.displayManager.sddm.enable;
      regreet = config.programs.regreet.enable;
      cosmicGreeter = config.services.displayManager.cosmic-greeter.enable;
      waybar = config.programs.waybar.enable;
      waylandEmacs = hasPackage "emacs-pgtk" config;
      x11Emacs = hasPackage "emacs" config;
    };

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

  giveLabPorts =
    virtualisation:
    let
      config = evaluate {
        myVirtualisation.enable = virtualisation;
        myLab = {
          enable = true;
          gitea = true;
        };
      };
    in
    {
      gitea = config.services.gitea.enable;
      isPortOpen = lib.elem 3000 config.networking.firewall.allowedTCPPorts;
    };

  giveGuiPackages =
    useGUI:
    let
      config = evaluate {
        myUi = { inherit useGUI; };
        myAudio.enable = true;
        myEmail.enable = true;
        myDevTools.drawingTools = true;
      };
    in
    {
      firefox = config.programs.firefox.enable;
    }
    // lib.genAttrs [ "discord" "drawio" "pavucontrol" "thunderbird-bin" ] (
      name: hasPackage name config
    );

  giveRunners =
    active:
    let
      runner = import (modulesDir + "/${runnerFile}") {
        inherit active;
        name = "runner";
        token = "token";
      };
    in
    lib.mapAttrs (_: instance: { inherit (instance) enable name url; })
      (evaluateWith [ runner ] { }).services.gitea-actions-runner.instances;

  declarativeWifi = evaluate { myWireless.enable = true; };
in
import ./assert-cases.nix {
  inherit pkgs;
  cases = {
    testNiri = {
      expr = giveDesktop "niri";
      expected = {
        session = null;
        sddm = false;
        regreet = true;
        cosmicGreeter = false;
        waybar = true;
        waylandEmacs = true;
        x11Emacs = false;
      };
    };
    testHyprland = {
      expr = giveDesktop "hyprland";
      expected = {
        session = "hyprland";
        sddm = true;
        regreet = false;
        cosmicGreeter = false;
        waybar = true;
        waylandEmacs = true;
        x11Emacs = false;
      };
    };
    testCosmic = {
      expr = giveDesktop "cosmic";
      expected = {
        session = null;
        sddm = false;
        regreet = false;
        cosmicGreeter = true;
        waybar = false;
        waylandEmacs = false;
        x11Emacs = true;
      };
    };

    testNiriInheritsUserPath = {
      expr = (evaluate { myUi.enable = true; }).systemd.user.services.niri.enableDefaultPath;
      expected = false;
    };

    testWifiDisabled = {
      expr = giveWifi { enable = false; };
      expected = {
        networkManager = false;
        networks = [ ];
        secrets = [ ];
        restarted = [ ];
      };
    };
    testWifiImperative = {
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
    testWifiDeclarative = {
      expr = giveWifi { enable = true; };
      expected = {
        networkManager = false;
        networks = [ "NOKIA-FE90" ];
        secrets = [ "wifi_password" ];
        restarted = [ "wpa_supplicant.service" ];
      };
    };
    # The Nix store is world-readable: only a reference to the password may reach it.
    testWifiPasswordStaysOutOfStore = {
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

    testGiteaOpensItsPort = {
      expr = giveLabPorts true;
      expected = {
        gitea = true;
        isPortOpen = true;
      };
    };
    testLabNeedsVirtualisation = {
      expr = giveLabPorts false;
      expected = {
        gitea = false;
        isPortOpen = false;
      };
    };

    testGuiPackages = {
      expr = map giveGuiPackages [
        true
        false
      ];
      expected =
        map
          (lib.genAttrs [
            "discord"
            "drawio"
            "firefox"
            "pavucontrol"
            "thunderbird-bin"
          ])
          [
            (_: true)
            (_: false)
          ];
    };

    testLazydockerFollowsDocker = {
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

    testGiteaRunner = {
      expr = map giveRunners [
        true
        false
      ];
      expected = [
        {
          runner = {
            enable = true;
            name = "runner";
            url = "http://192.168.18.14:3000";
          };
        }
        { }
      ];
    };
  };
}
