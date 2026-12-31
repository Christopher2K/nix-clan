{ config, pkgs, ... }:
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

  networking.hostId = "b2c02a51";

  services = {
    smartd = {
      enable = true;
      autodetect = false;
      devices = [
        { device = "/dev/disk/by-id/wwn-0x5000c500c0e3e714"; }
      ];
    };

    zfs = {
      autoScrub = {
        enable = true;
        interval = "monthly";
      };
      autoSnapshot = {
        enable = true;
        flags = "-k -p --utc";
        frequent = 0;
        hourly = 0;
        daily = 7;
        weekly = 4;
        monthly = 0;
      };
    };
  };

  users = {
    groups.restic = { };
    users.restic = {
      isSystemUser = true;
      group = "restic";
      home = "/storage/backups";
      createHome = false;
      shell = "${pkgs.bashInteractive}/bin/bash";
      openssh.authorizedKeys.keys = [
        config.clan.core.vars.generators.restic-backup.files.ssh-public-key.value
      ];
    };
  };

  systemd.tmpfiles.rules = [
    "d /storage/backups 0711 root root -"
    "d /storage/backups/lab-1 0700 restic restic -"
  ];
}
