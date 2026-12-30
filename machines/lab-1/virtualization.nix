{
  inputs,
  lib,
  ...
}:

let
  network = import ../../modules/network.nix;
  nixvirt = inputs.NixVirt;
in
{
  imports = [
    nixvirt.nixosModules.default
    ../../modules/cockpit.nix
  ];

  networking.firewall.interfaces.br0.allowedTCPPorts = [ 9090 ];

  users.users.christopher.extraGroups = [ "libvirtd" ];

  services.cockpit.allowed-origins = [ "https://${network.hosts.lab-1.address}:9090" ];

  systemd.tmpfiles.rules = [ "d /storage/libvirt 0755 root root - -" ];

  # Only QEMU is used; do not pull the unused, currently insecure cloud-hypervisor into the system.
  systemd.services.virtchd.path = lib.mkForce [ ];

  virtualisation.libvirt.enable = true;
}
