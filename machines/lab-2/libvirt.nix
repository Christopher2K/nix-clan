{
  inputs,
  lib,
  pkgs,
  ...
}:

let
  nixvirt = inputs.NixVirt;
in
{
  imports = [
    nixvirt.nixosModules.default
    ./vm/haos.nix
  ];

  networking.firewall.interfaces.br0.allowedTCPPorts = [ 9090 ];

  users.users.christopher.extraGroups = [ "libvirtd" ];

  services.cockpit.enable = true;

  environment.systemPackages = [ pkgs.cockpit-machines ];

  systemd.tmpfiles.rules = [ "d /storage/libvirt 0755 root root - -" ];

  # Only QEMU is used; do not pull the unused, currently insecure cloud-hypervisor into the system.
  systemd.services.virtchd.path = lib.mkForce [ ];

  virtualisation.libvirt.enable = true;
}
