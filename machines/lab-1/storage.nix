{
  boot = {
    supportedFilesystems = [ "zfs" ];
    zfs = {
      extraPools = [ "storage" ];
      forceImportRoot = false;
    };
  };

  # Disko's mount units already mount these datasets; `zfs mount -a` races them at
  # boot and can drop the host into emergency mode.
  systemd.services.zfs-mount.enable = false;

  networking.hostId = "69127cd3";

  services = {
    smartd = {
      enable = true;
      autodetect = false;
      devices = [
        { device = "/dev/disk/by-id/wwn-0x5000cca2b0c1e921"; }
        { device = "/dev/disk/by-id/wwn-0x5000cca2b0c1f625"; }
        { device = "/dev/disk/by-id/wwn-0x5000cca284d64c26"; }
        { device = "/dev/disk/by-id/wwn-0x5000cca284d63cb4"; }
      ];
    };

    zfs.autoScrub = {
      enable = true;
      interval = "monthly";
    };
  };
}
