{
  config,
  inputs,
  userName,
  ...
}:

{
  imports = [ inputs.sops-nix.nixosModules.sops ];
  sops.defaultSopsFile = ../secrets/secrets.yaml;
  sops.defaultSopsFormat = "yaml";
  # Installed by ./decrypt. Requires /home to be on the root filesystem.
  sops.age.keyFile = "${config.users.users.${userName}.home}/.config/sops/age/keys.txt";
}
