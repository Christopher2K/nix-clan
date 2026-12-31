{
  boot = {
    supportedFilesystems = [
      "nfs"
      "zfs"
    ];
    zfs = {
      extraPools = [ "storage" ];
      forceImportRoot = false;
    };
  };

  # Disko's mount units already mount these datasets; `zfs mount -a` races them at
  # boot and can drop the host into emergency mode.
  systemd.services.zfs-mount.enable = false;

  networking.hostId = "69127cd3";

  # Kavita (on lab-2) reads its data and library from lab-1's books dataset.
  users = {
    groups.kavita.gid = 10006;
    users.kavita = {
      uid = 10006;
      group = "kavita";
      isSystemUser = true;
      home = "/storage/books/kavita/data";
      createHome = false;
    };
  };

  systemd.tmpfiles.rules = [
    # 0755 so systemd-nspawn (running as root, squashed to nobody over NFS)
    # can traverse to the bind-mounted data/library directories.
    "d /storage/books/kavita 0755 10006 10006 -"
    "d /storage/books/kavita/data 0750 10006 10006 -"
    # The kavita module's tmpfiles runs as root inside the container, which is
    # squashed to nobody over NFS and cannot create this under a 0750 dir.
    "d /storage/books/kavita/data/config 0750 10006 10006 -"
    # 2770: setgid so new folders inherit the kavita group, shared over SMB.
    "d /storage/books/kavita/library 2770 10006 10006 -"
    # Jellyfin on lab-2 reads the media library over NFS; keep 0755 so
    # systemd-nspawn's root-squashed processes can traverse into it.
    "d /storage/media 0755 root root -"
  ];

  services.nfs.server = {
    enable = true;
    exports = ''
      /storage/books 192.168.1.51(rw,no_subtree_check)
      /storage/media 192.168.1.51(ro,no_subtree_check)
    '';
  };

  networking.firewall.interfaces.br0 = {
    allowedTCPPorts = [
      111
      2049
    ];
    allowedUDPPorts = [ 111 ];
  };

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
