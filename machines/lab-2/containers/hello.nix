{ config, lib, ... }:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
in
containerLib.mkBridgeContainer {
  name = "hello";
  localAddress = "192.168.1.211/24";
  stateVersion = config.system.stateVersion;

  config = {
    networking.firewall.allowedTCPPorts = [
      80
      443
    ];

    services.caddy = {
      enable = true;
      extraConfig = ''
        :80 {
          respond "Hello World!" 200
        }
      '';
    };
  };
}
