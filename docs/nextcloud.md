# Nextcloud on `lab-2`

Nextcloud runs in the native NixOS container named `nextcloud` at
`192.168.1.110/24`. Cloudflare Tunnel publishes it as
`https://cloud.coollab.dev`; no router forwarding or public origin ports are
used.

The container runs Nextcloud 35, PostgreSQL, Redis, Nginx, and `cloudflared`.
Nginx listens on loopback for the tunnel and on `192.168.1.110:80` for LAN-only
testing. Cloudflare terminates public HTTPS and forwards requests through its
encrypted tunnel to the local HTTP service; no router forwarding is used.

Persistent state is stored in the shared `storage/containers` ZFS dataset. Each
service uses ordinary directories rather than requiring a new dataset and mount
unit:

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/storage/containers/nextcloud/home` | `/var/lib/nextcloud` | Nextcloud configuration and primary file data |
| `/storage/containers/nextcloud/postgresql` | `/var/lib/postgresql` | Users, shares, and application metadata |

## Prepare Cloudflare

Create a dedicated remotely managed tunnel named `coollab-nextcloud` in the
Cloudflare dashboard. Add a public hostname with these values:

- Hostname: `cloud.coollab.dev`
- Service type: `HTTP`
- Service URL: `127.0.0.1:80`

When the dashboard asks you to install a connector, copy its **connector token**.
Only that tunnel-specific token is deployed to `lab-2`; no account API key,
account certificate, or `cert.pem` is needed. The dashboard manages the public
route, while the connector runs inside the Nextcloud container.

## First deployment

### 1. Create the shared dataset on `lab-2`

Create this once before activating its mount unit:

```bash
sudo zfs create \
  -o mountpoint=/storage/containers \
  -o com.sun:auto-snapshot=true \
  storage/containers
```

The dataset inherits LZ4 compression and `atime=off` from the pool. NixOS
creates per-service directories through `systemd.tmpfiles`, so adding another
service later does not require another dataset or mount unit.

### 2. Generate secrets

Generate the initial Nextcloud admin password:

```bash
clan vars generate lab-2 --generator nextcloud-admin
```

Generate the Cloudflare secret, pasting the dashboard connector token when
prompted:

```bash
clan vars generate lab-2 --generator cloudflared-nextcloud
```

### 3. Deploy

```bash
clan machines update lab-2
```

The host creates the bind-mount directories with fixed service UID/GIDs and
starts the container only after all required storage mounts are available.

## Initial account setup

Retrieve the generated initial admin password:

```bash
clan vars get lab-2 nextcloud-admin/admin-password
```

Then sign in as `admin` at `https://cloud.coollab.dev`, create a separate
personal, non-administrator user, and enable 2FA.

## Operations

Enter the container from `lab-2`:

```bash
sudo nixos-container root-login nextcloud
```

Check the main services inside it:

```bash
systemctl status \
  nextcloud-setup.service \
  phpfpm-nextcloud.service \
  postgresql.service \
  redis-nextcloud.service \
  nginx.service \
  cloudflared-tunnel-coollab-nextcloud.service
```

Useful Nextcloud commands can be run from the host:

```bash
sudo nixos-container run nextcloud -- nextcloud-occ status
```

## Sharing and Cloudflare limits

Use passwords and expiration dates on public links. Create file-drop folders
only on Nextcloud-owned primary storage.
Do not put Cloudflare Access in front of the whole instance unless public
sharing and all clients have been tested with that policy.

Cloudflare limits individual upload requests to 100 MB on Free/Pro, 200 MB on
Business, and a configurable limit on Enterprise. Nextcloud's chunked uploads
can transfer larger files when each chunk remains below the applicable limit.
A `413` response generally indicates that a request exceeded Cloudflare's
limit, even when Nextcloud's PHP limit is higher.

## Secrets and upgrades

The admin password file is used only during initial Nextcloud setup. Regenerating
it does not change an existing account password; change account passwords in
Nextcloud instead.

Rotate only the tunnel credential when necessary:

```bash
clan vars generate lab-2 --generator cloudflared-nextcloud --regenerate
```

Upgrade Nextcloud one major version at a time and back up the shared container
dataset first. Rolling back NixOS code does not roll back a Nextcloud database
upgrade.

For an application-consistent backup, put Nextcloud in maintenance mode, take a
PostgreSQL dump, and snapshot `storage/containers`. A ZFS snapshot by itself is
crash-consistent, not a complete application-level backup strategy.

## Disable public access

Remove or disable the Cloudflare public hostname route, or stop
`cloudflared-tunnel-coollab-nextcloud.service` in the container. This makes the
service inaccessible without deleting any data. Container and dataset removal
are separate operations; disabling the service never requires destroying a
dataset.
