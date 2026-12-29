{
  inputs,
  ...
}:

{
  imports = [ inputs.sops-nix.nixosModules.sops ];
  sops.defaultSopsFile = ../secrets/secrets.yaml;
  sops.defaultSopsFormat = "yaml";
  sops.secrets.wifi_name = { };
  sops.secrets.wifi_password = { };
  sops.secrets.user_password = { };
}
