{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.flaresolverr;
  localAddress = service.address;
  webPort = 8191;
in
containerLib.mkBridgeContainer {
  name = "flaresolverr";
  localAddress = "${localAddress}/${toString network.lan.prefixLength}";
  machineHostName = service.machineHostName;
  stateVersion = config.system.stateVersion;

  bindMounts = { };

  config = {
    networking.firewall.interfaces.eth0.allowedTCPPorts = [ webPort ];

    # Stateless backend proxy for Prowlarr (browser profiles live in /run tmpfs).
    services.flaresolverr = {
      enable = true;
      openFirewall = false;
      port = webPort;
    };
  };
}
