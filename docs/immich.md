# Immich on `lab-1`

Immich runs in the native NixOS container named `immich` at
`192.168.1.103/24`. Cloudflare Tunnel publishes it as
`https://photos.coollab.dev`; no router forwarding or public origin ports are
used.

The container runs Immich, its machine-learning service, PostgreSQL, Redis, and
`cloudflared`. Immich listens on port `2283` for both the loopback tunnel origin
and direct LAN access. Cloudflare terminates public HTTPS and forwards requests
through its encrypted tunnel to `http://127.0.0.1:2283`.

The server and machine-learning packages and the Immich NixOS module come from
the separately pinned `nixpkgs-immich` input. The rest of `lab-1` remains on the
Clan-controlled NixOS 26.05 package set. This avoids deploying the vulnerable
Immich 2.7.5 package from that older package set without upgrading the entire
host.

## Persistent storage

Persistent state is stored in ordinary directories on the shared
`storage/containers` ZFS dataset:

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/storage/containers/immich/library` | `/var/lib/immich` | Original media, uploads, thumbnails, and encoded media |
| `/storage/containers/immich/postgresql` | `/var/lib/postgresql` | Users, albums, metadata, and search indexes |

The Immich directories use fixed UID/GID `10002`. PostgreSQL uses the NixOS
module's UID/GID `71`. Both directories are writable and use mode `0700`.
Machine-learning cache and Redis state do not have separate persistent mounts.

## Prepare Cloudflare

Create a dedicated remotely managed tunnel named `coollab-immich` in the
Cloudflare dashboard. Initially leave its public hostname route disabled or
uncreated so the first administrator can be created over the LAN.

When the dashboard asks you to install a connector, copy its **connector token**.
Only that tunnel-specific token is deployed to `lab-1`; no account API key,
account certificate, or `cert.pem` is needed.

After the initial account setup, add a public hostname with these values:

- Hostname: `photos.coollab.dev`
- Service type: `HTTP`
- Service URL: `127.0.0.1:2283`

Avoid putting Cloudflare Access in front of Immich initially. Its authentication
flow and custom headers can prevent mobile clients, uploads, and video playback
from working correctly.

## First deployment

### 1. Confirm the network and storage

Confirm that `192.168.1.103` is unused and outside DHCP allocations. Ensure the
shared dataset exists before deployment:

```bash
sudo zfs list storage/containers
```

If it does not exist, create it once:

```bash
sudo zfs create \
  -o mountpoint=/storage/containers \
  -o com.sun:auto-snapshot=true \
  storage/containers
```

NixOS creates the per-service directories through `systemd.tmpfiles`; Immich
does not require another dataset or mount unit.

### 2. Generate the Cloudflare secret

Paste the dashboard connector token when prompted:

```bash
clan vars generate lab-1 --generator cloudflared-immich
```

PostgreSQL uses local Unix-socket authentication, so no database-password secret
is required.

### 3. Validate and deploy

```bash
nix flake check --no-build
nix build .#nixosConfigurations.lab-1.config.system.build.toplevel
clan machines update lab-1
```

The host creates the bind-mount directories with fixed service UID/GIDs and
starts the container only after the shared storage mount is available.

## Initial account setup

Open `http://192.168.1.103:2283` before adding the Cloudflare public hostname.
Create the initial administrator, create a separate everyday user, and enable
2FA. Set Immich's external domain to `https://photos.coollab.dev` in the
administration settings, then enable the Cloudflare public hostname.

## Operations

Enter the container from `lab-1`:

```bash
sudo nixos-container root-login immich
```

Check the container and its main services:

```bash
sudo systemctl status container@immich.service
sudo nixos-container run immich -- systemctl --failed
sudo nixos-container run immich -- systemctl status \
  immich-server.service \
  immich-machine-learning.service \
  postgresql.service \
  redis-immich.service \
  cloudflared-tunnel-coollab-immich.service
```

Inspect application logs from the host:

```bash
sudo nixos-container run immich -- journalctl -u immich-server.service -n 100 --no-pager
```

Test the loopback tunnel origin inside the container:

```bash
sudo nixos-container run immich -- curl http://127.0.0.1:2283/api/server/ping
```

## LAN access and Cloudflare upload limits

Cloudflare limits individual upload requests according to the account plan.
On Free and Pro plans, requests over 100 MB can fail. Immich does not reliably
split each asset into smaller upload requests, so changing the origin's upload
settings does not remove this Cloudflare limit.

Use `http://192.168.1.103:2283` for large uploads on the home network. Immich's
mobile apps support automatic URL switching between a local-network URL and the
public URL. A VPN is another option for remote large-file uploads without
Cloudflare's HTTP proxy limit.

A `413` response generally means the request exceeded Cloudflare's limit rather
than an Immich origin limit.

## Backups and upgrades

Back up both the media library and PostgreSQL. For an application-consistent
backup, take a PostgreSQL dump and snapshot `storage/containers` while the
database state is coordinated with that dump. A ZFS snapshot by itself is
crash-consistent, not a complete application-level backup strategy.

Back up before upgrading Immich, and review the release notes for every
intervening release. Rolling back NixOS code does not roll back an Immich
database migration.

Rotate only the tunnel credential when necessary:

```bash
clan vars generate lab-1 --generator cloudflared-immich --regenerate
```

## Disable public access

Remove or disable the Cloudflare public hostname route, or stop
`cloudflared-tunnel-coollab-immich.service` in the container. Direct LAN access
remains available at `http://192.168.1.103:2283`. Disabling public access does
not delete media, database state, secrets, or datasets.
