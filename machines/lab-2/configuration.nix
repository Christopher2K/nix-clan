{
  imports = [
    ./containers/doop.nix
    ./containers/executor.nix
    ./containers/immich.nix
    ./containers/nextcloud.nix
    ./containers/omniroute.nix
    ./containers/smtp-relay.nix
    ./containers/vaultwarden.nix
    ./disko-data.nix
    ./virtualization.nix
    ./vm/haos.nix
    ./zfs.nix
  ];

  networking = {
    useDHCP = false;

    bridges.br0.interfaces = [ "eno1" ];

    interfaces.br0.ipv4.addresses = [
      {
        address = "192.168.1.13";
        prefixLength = 24;
      }
    ];

    defaultGateway = {
      address = "192.168.1.1";
      interface = "br0";
    };

    nameservers = [ "192.168.1.1" ];
  };
}
