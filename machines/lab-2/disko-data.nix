{
  disko.devices = {
    disk.data = {
      type = "disk";
      device = "/dev/disk/by-id/wwn-0x5000c500c0e3e714";
      content = {
        type = "gpt";
        partitions.zfs = {
          size = "100%";
          content = {
            type = "zfs";
            pool = "storage";
          };
        };
      };
    };

    zpool.storage = {
      type = "zpool";
      options.ashift = "12";

      rootFsOptions = {
        atime = "off";
        canmount = "off";
        compression = "lz4";
        mountpoint = "none";
        "com.sun:auto-snapshot" = "false";
      };

      datasets = {
        share = {
          type = "zfs_fs";
          mountpoint = "/storage/share";
          options = {
            quota = "1T";
            "com.sun:auto-snapshot" = "true";
            "com.sun:auto-snapshot:frequent" = "false";
            "com.sun:auto-snapshot:hourly" = "false";
            "com.sun:auto-snapshot:monthly" = "false";
          };
        };

        backups = {
          type = "zfs_fs";
          mountpoint = "/storage/backups";
          options = {
            quota = "2T";
            "com.sun:auto-snapshot" = "true";
            "com.sun:auto-snapshot:frequent" = "false";
            "com.sun:auto-snapshot:hourly" = "false";
            "com.sun:auto-snapshot:weekly" = "false";
            "com.sun:auto-snapshot:monthly" = "false";
          };
        };

        containers = {
          type = "zfs_fs";
          mountpoint = "/storage/containers";
          options."com.sun:auto-snapshot" = "true";
        };
      };
    };
  };
}
