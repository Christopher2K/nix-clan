{ pkgs, ... }:

{
  services.cockpit = {
    enable = true;
    plugins = [ pkgs.cockpit-machines ];
  };

  users.users.libvirtdbus.extraGroups = [ "libvirtd" ];

  systemd.services.libvirt-dbus.serviceConfig.SupplementaryGroups = [
    "qemu-libvirtd"
    "libvirtd"
  ];

  virtualisation.libvirtd.dbus.enable = true;
}
