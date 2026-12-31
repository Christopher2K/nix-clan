{ lib, pkgs, ... }:
let
  network = import ../../modules/network.nix;
  host = network.hosts.lab-2;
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
    ./disko-data.nix
    ./samba.nix
    ./storage.nix

    # Containers
    ./containers/jellyfin.nix
    ./containers/kavita.nix
  ];

  networking = {
    useDHCP = false;

    bridges.br0.interfaces = [ "enp2s0" ];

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

  environment.systemPackages = [ pkgs.ethtool ];

  # eno1 is the onboard e1000e NIC; br0 uses the separate igc enp2s0 NIC.
  systemd.services.ethtool-eno1 = {
    description = "Disable TSO and GSO on the onboard Intel NIC";
    wantedBy = [ "multi-user.target" ];
    after = [ "sys-subsystem-net-devices-eno1.device" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.ethtool}/bin/ethtool -K eno1 tso off gso off";
    };
  };
}
