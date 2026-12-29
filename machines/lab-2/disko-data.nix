{ lib, ... }:

let
  dataDisk = device: {
    type = "disk";
    inherit device;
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
in
{
  disko.devices = {
    disk = lib.mapAttrs (_: dataDisk) {
      "hdd12-a" = "/dev/disk/by-id/wwn-0x5000cca2b0c1e921";
      "hdd12-b" = "/dev/disk/by-id/wwn-0x5000cca2b0c1f625";
      "hdd16-a" = "/dev/disk/by-id/wwn-0x5000cca284d64c26";
      "hdd16-b" = "/dev/disk/by-id/wwn-0x5000cca284d63cb4";
    };

    zpool.storage = {
      type = "zpool";
      mode.topology = {
        type = "topology";
        vdev = [
          {
            mode = "mirror";
            members = [
              "hdd12-a"
              "hdd12-b"
            ];
          }
          {
            mode = "mirror";
            members = [
              "hdd16-a"
              "hdd16-b"
            ];
          }
        ];
      };

      options.ashift = "12";

      rootFsOptions = {
        atime = "off";
        canmount = "off";
        compression = "lz4";
        mountpoint = "none";
        "com.sun:auto-snapshot" = "false";
      };

      datasets = {
        documents = {
          type = "zfs_fs";
          mountpoint = "/storage/documents";
          options."com.sun:auto-snapshot" = "true";
        };

        books = {
          type = "zfs_fs";
          mountpoint = "/storage/books";
          options."com.sun:auto-snapshot" = "true";
        };

        media = {
          type = "zfs_fs";
          mountpoint = "/storage/media";
          options = {
            "com.sun:auto-snapshot" = "false";
          };
        };

        containers = {
          type = "zfs_fs";
          mountpoint = "/storage/containers";
          options."com.sun:auto-snapshot" = "true";
        };

        incus = {
          type = "zfs_fs";
          options = {
            canmount = "off";
            mountpoint = "none";
            "com.sun:auto-snapshot" = "false";
          };
        };
      };
    };
  };
}
