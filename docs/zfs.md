# ZFS storage on `lab-2`

`lab-2` has a ZFS pool named `storage` backed by two mirrored vdevs:

```text
storage
├── mirror-0: two 12 TB HDDs
└── mirror-1: two 16 TB HDDs
```

This is striped-mirror storage, similar to RAID 10. The pool can survive one
failed disk in each mirror, but losing both disks in either mirror loses the
pool. ZFS redundancy and snapshots are not backups.

The pool uses `ashift=12`, LZ4 compression, and `atime=off`. Monthly scrubs,
SMART monitoring, boot-time imports, and automatic snapshots are configured in
`machines/lab-2/zfs.nix`. Clan enables the ZFS snapshot timers; individual
datasets opt in with `com.sun:auto-snapshot=true`.

Datasets are declared in `machines/lab-2/disko-data.nix`:

| Dataset | Mountpoint | Automatic snapshots |
| --- | --- | --- |
| `storage/books` | `/storage/books` | Enabled |
| `storage/media` | `/storage/media` | Disabled |
| `storage/containers` | `/storage/containers` | Enabled |
| `storage/incus` | None | Retained temporarily for Incus rollback |
| `storage/libvirt` | `/storage/libvirt` | Disabled |

Datasets share the pool's free space dynamically. They have no individual
quotas unless explicitly configured.

## Disko and NixOS have different responsibilities

Disko declares disks, pools, datasets, and their ZFS properties. Its `_config`
output also generates NixOS mount units. However, **`nixos-rebuild` and Clan
updates do not run Disko provisioning**:

- Adding a dataset to the configuration does not create it during a rebuild.
- Removing a dataset from the configuration does not delete it or its data.
- Removing a NixOS mount unit does not necessarily change the dataset's ZFS
  `mountpoint` or `canmount` properties.
- Changing a dataset name in the configuration does not rename the existing
  dataset.

Create or update the ZFS state **before** activating a configuration that mounts
it. Otherwise, the rebuild or next boot can fail with errors such as
`failed to mount /storage/books` because the dataset does not exist yet.

For routine dataset changes, use Disko's `format,mount` mode only. Never use
`destroy,format,mount` against a populated pool: destroy mode wipes the selected
disks.

## Inspect the current state

```bash
zpool status storage
zfs list -o name,mountpoint,canmount,mounted,quota,reservation -r storage
zfs list -t snapshot -r storage
findmnt /storage/books
```

Use the actual ZFS state, not only the Nix configuration, when diagnosing mount
failures.

## Add a dataset

First add a matching declaration to
`machines/lab-2/disko-data.nix`. Then create it before updating `lab-2`:

```bash
sudo zfs create \
  -o mountpoint=/storage/example \
  -o com.sun:auto-snapshot=true \
  storage/example
```

The dataset inherits `compression=lz4` and `atime=off` from `storage`. After
`storage/example` exists and is mounted, deploy the configuration:

```bash
clan machines update lab-2
```

Alternatively, apply the data-only Disko configuration in `format,mount` mode
before deploying. Do not run the OS Disko configuration: the data-only
configuration is exposed separately as `diskoConfigurations."lab-2-data"` to
avoid including the NVMe system disk.

To create a child dataset:

```bash
sudo zfs create storage/books/archive
```

Without an explicit mountpoint, the child inherits its parent's mountpoint and
appears at `/storage/books/archive`. Declare it in Disko as well if NixOS
should manage its mount and properties.

## Change a mountpoint

Stop applications using the dataset, update its ZFS property, and update the
Disko declaration before deploying:

```bash
sudo zfs set mountpoint=/storage/library storage/books
```

Changing a mountpoint changes where the dataset appears; it does not move or
copy its contents.

To stop mounting a dataset without deleting it:

```bash
sudo zfs unmount storage/books
sudo zfs set mountpoint=none canmount=off storage/books
```

Remove the corresponding `mountpoint` declaration and set the same options in
Disko so a future Disko run does not restore the old mountpoint.

## Remove a dataset

Removing a declaration only removes it from Nix management. It leaves the
actual dataset and all data intact.

After verifying that the data is no longer needed and any required backup
exists, deletion is an explicit destructive operation:

```bash
sudo zfs destroy storage/books
```

Do not use recursive destruction merely to bypass snapshots or child datasets;
inspect those dependents first with `zfs list -r storage/books` and
`zfs list -t snapshot -r storage/books`.

## Quotas and reserved space

Limit how much a dataset and its children can consume:

```bash
sudo zfs set quota=2T storage/media
```

Reserve space for a dataset and its children:

```bash
sudo zfs set reservation=500G storage/books
```

Remove either limit by setting it to `none`. Record persistent quota and
reservation settings in the dataset's Disko `options` as well.

## Snapshots and maintenance

Create a manual snapshot before a risky change:

```bash
sudo zfs snapshot storage/books@before-change
```

Run a scrub and inspect its progress:

```bash
sudo zpool scrub storage
zpool status storage
```

Snapshots consume pool space as data changes and remain inside the same failure
domain as the pool. Replicate important data to independent storage for actual
backup protection.
