{
  containers.hello = {
    autoStart = true;
    privateNetwork = true;
    hostBridge = "br0";
    localAddress = "192.168.1.211/24";

    config = { ... }: {
      networking.hostName = "hello";

      networking.firewall.allowedTCPPorts = [
        80
        443
      ];

      services.caddy.enable = true;
      services.caddy.extraConfig = ''
        :80 {
          respond "Hello World!" 200
        }
      '';

      services.openssh.enable = true;
      users.users.root.openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII/oNZxZ3Gwb8oVNwd2UdGJeXlkqYut1K2ViHNY8omkq admin-machine-1"
      ];
    };
  };
}
