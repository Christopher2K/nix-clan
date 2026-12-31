# `lab-2` storage, SMB, and Restic backups

`lab-2` uses its 4 TB SATA disk for a single ZFS pool named `storage`. Its NVMe
OS disk is separate. The pool has two datasets with quotas rather than fixed-size
partitions:

| Dataset | Mountpoint | Quota | Purpose |
| --- | --- | --- | --- |
| `storage/share` | `/storage/share` | 1 TiB | Authenticated SMB file sharing |
| `storage/backups` | `/storage/backups` | 2 TiB | Restic repositories; not shared over SMB |

The remaining pool space provides room for snapshots and future growth. Both
datasets use LZ4 compression and `atime=off`. `lab-2` runs monthly scrubs and
SMART monitoring. The SMB dataset has daily and weekly snapshots; the backup
dataset has daily destination snapshots to protect recently written repository
data from client-side deletion.

This is single-disk storage. ZFS snapshots and quotas do not provide redundancy,
and an off-host backup in the same building is not an off-site backup.

## Provision the data disk

The data-only declarations are in `machines/lab-2/disko-data.nix` and are also
exposed as `diskoConfigurations."lab-2-data"`. NixOS rebuilds and Clan updates do
not provision them.

**Formatting permanently erases the selected disk.** Inspect the live disk and
migrate any existing data first. Use the stable device ID
`/dev/disk/by-id/wwn-0x5000c500c0e3e714`, never a letter such as `/dev/sda`.
Never run the generated OS Disko configuration in `machines/lab-2/disko.nix`.

After confirming that the disk is disposable, clear the former single ext4
partition's signatures. This is an explicit destructive step:

```bash
ssh root@192.168.1.51 '
  disk=/dev/disk/by-id/wwn-0x5000c500c0e3e714
  wipefs -a "${disk}1"
  wipefs -a "$disk"
'
```

Then build the **data-only** `format,mount` script, copy its closure to `lab-2`,
and run it there. The running system must already have its matching ZFS kernel
module loaded; the deployed `lab-2` configuration provides it automatically.

```bash
script=$(nix build --impure --expr '
  let
    flake = builtins.getFlake "path:/home/christopher/nix-clan";
    pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
    disko = import "${flake.inputs.clan-core.inputs.disko}" {
      inherit (pkgs) lib;
      rootMountPoint = "/";
    };
  in
    disko._cliFormatMount flake.diskoConfigurations."lab-2-data" pkgs
' --no-link --print-out-paths)
nix copy --to ssh://root@192.168.1.51 "$script"
ssh root@192.168.1.51 "$script/bin/disko-format-mount"
```

Do not build `nixosConfigurations.lab-2.config.system.build.formatMount` for
this step: the full NixOS configuration also contains the generated NVMe OS
Disko declaration. Do not use `destroy,format,mount` for this deployment or for
routine changes. Provision the pool before deploying a configuration that
mounts it.

## Generate credentials

The required generators are:

```bash
clan vars generate lab-1 --generator restic-backup --flake path:.
clan vars generate lab-2 --generator samba-christopher --flake path:.
```

The Restic generator is shared so `lab-2` receives the public key and `lab-1`
can authenticate to the repository. Keep an offline copy of the repository
password in a password manager or other independent secret store:

```bash
clan vars get lab-1 restic-backup/repository-password --flake path:.
```

Losing every copy of this password makes the encrypted Restic repository
unrecoverable. An SSH key can be replaced; the repository password cannot.

## SMB access

Connect to:

```text
\\192.168.1.51\share
```

Use the `christopher` account and retrieve its dedicated SMB password with:

```bash
clan vars get lab-2 samba-christopher/password --flake path:.
```

Samba accepts LAN connections on TCP 445 only. Guest access and NetBIOS are
disabled. Files are created with group `smbshare`. The backup repository is not
an SMB share and should not be browsed or modified by clients.

After rotating the Samba password generator, restart
`samba-christopher-password.service` on `lab-2` and then reconnect clients.

## Restic schedule and coverage

`lab-1` pushes an encrypted, deduplicated repository over SFTP to
`/storage/backups/lab-1` on `lab-2`. SSH host verification is pinned to the
existing `lab-2` host key in `modules/keys.nix`.

The main job runs daily at 02:30 in `America/New_York`. The hosts remain on UTC;
the systemd calendar expressions include the timezone explicitly. The job
retains:

- 7 daily snapshots
- 4 weekly snapshots
- 6 monthly snapshots

A separate check job runs Sunday at 04:30 in `America/New_York` and reads a 5%
subset of repository data.
The job includes:

| Source | Backup method |
| --- | --- |
| Nextcloud | Maintenance mode, PostgreSQL dump, ZFS file snapshot |
| Doop | Brief application stop, PostgreSQL dump, ZFS file snapshot |
| Immich | Brief server stop, PostgreSQL dump, ZFS library snapshot |
| Executor | Brief application stop and ZFS data snapshot |
| OmniRoute | SQLite online backup plus ZFS data snapshot; live SQLite files excluded |
| Vaultwarden | Nightly application backup refreshed before the ZFS snapshot |
| Books | ZFS-backed source path |
| Home Assistant | Built-in backups placed in `/storage/backups/home-assistant` |

The affected Nextcloud, Doop, Immich, and Executor applications are restarted
immediately after the dumps and ZFS snapshot, before the network transfer. The
preparation script attempts to restart them even when a later preparation step
fails. The temporary `storage/containers@restic-backup` snapshot is removed
after the Restic job.

Home Assistant's built-in backup creation is not automated here. Copy its backup
files to `/storage/backups/home-assistant` on `lab-1` before the scheduled job.
The general SMB dataset on `lab-2`, replaceable media, live PostgreSQL data
directories, and VM QCOW2 images are not included. This repository and its Clan
vars also require a separate Git/offline copy; they are not automatically read
from the admin workstation by the `lab-1` job.

## Deploy and run

Validate and deploy only after the data pool exists:

```bash
nix flake check path:. --no-build
nix build path:.#nixosConfigurations.lab-1.config.system.build.toplevel
nix build path:.#nixosConfigurations.lab-2.config.system.build.toplevel
clan machines update lab-2 --flake path:. --target-host root@192.168.1.51
clan machines update lab-1 --flake path:. --target-host root@192.168.1.50
```

Start the first backup manually and inspect it:

```bash
ssh root@192.168.1.50 systemctl start restic-backups-lab-1.service
ssh root@192.168.1.50 systemctl status restic-backups-lab-1.service --no-pager
ssh root@192.168.1.50 restic-lab-1 snapshots
ssh root@192.168.1.50 systemctl start restic-backups-lab-1-check.service
```

Check timers and destination capacity with:

```bash
ssh root@192.168.1.50 systemctl list-timers 'restic-backups-*' --no-pager
ssh root@192.168.1.51 zpool status storage
ssh root@192.168.1.51 zfs list -o name,used,avail,quota,mountpoint -r storage
```

## Restore

List snapshots and files before restoring:

```bash
restic-lab-1 snapshots
restic-lab-1 ls latest
restic-lab-1 restore latest --target /storage/restore
```

Restoring into `/storage/restore` does not overwrite live application data.
Follow each service's document for its application-specific restore procedure,
and verify the restored database and files before replacing current state.
Perform a real test restore after the first backup and periodically thereafter.
