{
  config,
  pkgs,
  ...
}:
let
  keys = import ../../modules/keys.nix;
  network = import ../../modules/network.nix;
  credentials = config.clan.core.vars.generators.restic-backup.files;
  snapshotName = "storage/containers@restic-backup";
  snapshotRoot = "/storage/containers/.zfs/snapshot/restic-backup";
  staging = "/storage/backups/restic";
  repositorySettings = {
    repository = "sftp:restic@${network.hosts.lab-2.address}:/storage/backups/lab-1";
    passwordFile = credentials.repository-password.path;
    extraOptions = [
      "sftp.command='ssh restic@${network.hosts.lab-2.address} -i ${credentials.ssh-private-key.path} -o IdentitiesOnly=yes -o BatchMode=yes -s sftp'"
    ];
  };
in
{
  programs.ssh.knownHosts.lab-2 = {
    hostNames = [ network.hosts.lab-2.address ];
    publicKey = keys.hosts.lab-2;
  };

  services.restic.backups = {
    lab-1 = repositorySettings // {
      initialize = true;
      paths = [
        staging
        "${snapshotRoot}/doop/data"
        "${snapshotRoot}/executor/data"
        "${snapshotRoot}/immich/library"
        "${snapshotRoot}/nextcloud/home"
        "${snapshotRoot}/omniroute/data"
        "${snapshotRoot}/vaultwarden/backups"
        "/storage/backups/home-assistant"
        "/storage/books"
      ];
      exclude = [
        "${snapshotRoot}/omniroute/data/storage.sqlite"
        "${snapshotRoot}/omniroute/data/storage.sqlite-shm"
        "${snapshotRoot}/omniroute/data/storage.sqlite-wal"
      ];
      extraBackupArgs = [
        "--exclude-caches"
        "--tag=lab-1"
      ];
      pruneOpts = [
        "--keep-daily 7"
        "--keep-weekly 4"
        "--keep-monthly 6"
      ];
      timerConfig = {
        OnCalendar = "*-*-* 02:30:00 America/New_York";
        Persistent = true;
      };

      backupPrepareCommand = ''
        set -euo pipefail
        umask 077

        install -d -m 0700 ${staging}
        rm -f ${staging}/doop.sql \
          ${staging}/immich.sql \
          ${staging}/nextcloud.sql \
          ${staging}/omniroute.sqlite3

        if zfs list -H -t snapshot ${snapshotName} >/dev/null 2>&1; then
          zfs destroy ${snapshotName}
        fi

        restore_applications() {
          nixos-container run nextcloud -- sudo -u nextcloud nextcloud-occ \
            maintenance:mode --off >/dev/null 2>&1 || true
          nixos-container run doop -- systemctl start doop.service || true
          nixos-container run immich -- systemctl start immich-server.service || true
          nixos-container run executor -- systemctl start podman-executor.service || true
        }
        trap restore_applications EXIT

        nixos-container run nextcloud -- sudo -u nextcloud nextcloud-occ \
          maintenance:mode --on
        nixos-container run doop -- systemctl stop doop.service
        nixos-container run immich -- systemctl stop immich-server.service
        nixos-container run executor -- systemctl stop podman-executor.service

        nixos-container run vaultwarden -- systemctl start backup-vaultwarden.service
        nixos-container run nextcloud -- sudo -u postgres pg_dump nextcloud > ${staging}/nextcloud.sql
        nixos-container run doop -- sudo -u postgres pg_dump doop > ${staging}/doop.sql
        nixos-container run immich -- sudo -u postgres pg_dump immich > ${staging}/immich.sql
        sqlite3 /storage/containers/omniroute/data/storage.sqlite \
          ".backup '${staging}/omniroute.sqlite3'"
        test "$(sqlite3 ${staging}/omniroute.sqlite3 'PRAGMA integrity_check;')" = "ok"

        zfs snapshot ${snapshotName}

        restore_applications
        trap - EXIT
      '';

      backupCleanupCommand = ''
        if zfs list -H -t snapshot ${snapshotName} >/dev/null 2>&1; then
          zfs destroy ${snapshotName}
        fi
      '';
    };

    lab-1-check = repositorySettings // {
      createWrapper = false;
      paths = [ ];
      runCheck = true;
      checkOpts = [ "--read-data-subset=5%" ];
      timerConfig = {
        OnCalendar = "Sun *-*-* 04:30:00 America/New_York";
        Persistent = true;
      };
    };
  };

  systemd = {
    tmpfiles.rules = [
      "d /storage/backups 0700 root root -"
      "d /storage/backups/home-assistant 0700 root root -"
      "d /storage/backups/restic 0700 root root -"
    ];

    services = {
      restic-backups-lab-1 = {
        path = [
          pkgs.coreutils
          pkgs.nixos-container
          pkgs.sqlite
          pkgs.zfs
        ];
        unitConfig.RequiresMountsFor = "/storage/containers";
      };
      restic-backups-lab-1-check.serviceConfig.TimeoutStartSec = "2h";
    };
  };
}
