{ ... }:
{
  networking = {
    nftables.enable = true;
    firewall.interfaces.br0.allowedTCPPorts = [ 8443 ];
  };

  users.users.christopher.extraGroups = [ "incus-admin" ];

  virtualisation.incus = {
    enable = true;
    ui.enable = true;

    preseed = {
      config."core.https_address" = "192.168.1.13:8443";

      storage_pools = [
        {
          name = "default";
          driver = "zfs";
          config.source = "storage/incus";
        }
      ];

      profiles = [
        {
          name = "default";
          devices = {
            root = {
              path = "/";
              pool = "default";
              type = "disk";
            };
            eth0 = {
              name = "eth0";
              nictype = "bridged";
              parent = "br0";
              type = "nic";
            };
          };
        }
      ];
    };
  };
}
