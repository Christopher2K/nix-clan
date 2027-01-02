{ lib, ... }:

let
  network = import ../../modules/network.nix;
  host = network.hosts.lab-1;
  staticAddresses =
    lib.mapAttrsToList (_: machine: machine.address) network.hosts
    ++ lib.mapAttrsToList (_: service: service.address) network.services;
in
{
  assertions = [
    {
      assertion = builtins.length staticAddresses == builtins.length (lib.unique staticAddresses);
      message = "Duplicate static IPv4 address in modules/network.nix";
    }
  ];

  imports = [
    # Shared modules
    ../../modules/restic-credentials.nix

    # Configuration
    ./backups.nix
    ./disko-data.nix
    ./samba.nix
    ./storage.nix
    ./virtualization.nix

    # Containers
    ./containers/bazarr.nix
    ./containers/coollab-https.nix
    ./containers/doop.nix
    ./containers/executor.nix
    ./containers/flaresolverr.nix
    ./containers/immich.nix
    ./containers/nextcloud.nix
    ./containers/omniroute.nix
    ./containers/prowlarr.nix
    ./containers/radarr.nix
    ./containers/sabnzbd.nix
    ./containers/readarr.nix
    ./containers/seerr.nix
    ./containers/smtp-relay.nix
    ./containers/sonarr.nix
    ./containers/transmission.nix
    ./containers/vaultwarden.nix

    # VMs
    ./vm/haos.nix
  ];

  networking = {
    useDHCP = false;

    bridges.br0.interfaces = [ "eno1" ];

    interfaces.br0.ipv4.addresses = [
      {
        address = host.address;
        prefixLength = network.lan.prefixLength;
      }
    ];

    defaultGateway = {
      address = network.lan.gateway;
      interface = "br0";
    };

    nameservers = network.lan.nameservers;
  };
}
