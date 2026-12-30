# Vaultwarden on `lab-2`

Vaultwarden runs in the native NixOS container named `vaultwarden` at
`192.168.1.105/24`. Tailscale Serve provides tailnet-only HTTPS access at
`https://vaultwarden.toyger-bass.ts.net` and proxies to Vaultwarden on
`127.0.0.1:8222`. No application port is exposed to the LAN or public internet.

Tailscale uses userspace networking, so the container does not need a TUN device
or `NET_ADMIN`. Tailscale Funnel remains disabled. Open registration is disabled
and administrators can invite users through the admin interface.

## SMTP

Vaultwarden submits mail directly to the existing homelab relay:

| Setting | Value |
| --- | --- |
| SMTP host | `192.168.1.104` |
| SMTP port | `25` |
| LAN encryption and authentication | Disabled |
| From address | `hey@notifications.coollab.dev` |
| From name | `Vaultwarden` |

The relay accepts the container through its LAN allowlist and provides the
authenticated, certificate-verified SMTP2GO connection. Vaultwarden does not
need the upstream SMTP2GO credentials.

Invitation links use `https://vaultwarden.toyger-bass.ts.net`. Recipients must
join the tailnet and connect Tailscale before opening their invitation.

## Persistent storage

The shared `storage/containers` ZFS dataset holds application data, SQLite
backups, and the Tailscale node identity:

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/storage/containers/vaultwarden/data` | `/var/lib/vaultwarden` | Database, attachments, Sends, keys, and admin configuration |
| `/storage/containers/vaultwarden/backups` | `/var/backup/vaultwarden` | Nightly application-level SQLite and file backup |
| `/storage/containers/vaultwarden/tailscale` | `/var/lib/tailscale` | Tailscale identity and persistent Serve configuration |

The Vaultwarden directories use fixed UID/GID `10004`. The NixOS backup service
uses SQLite's online backup API and runs nightly at 23:00 by default. It is
skipped until the database exists, avoiding an empty-data failure on first boot.
ZFS snapshots and the backup directory remain on the same pool, so important
data also needs an encrypted, independent off-host copy.

## Generate the admin secret

Generate a random admin token and an environment file containing its Argon2id
PHC hash:

```bash
clan vars generate lab-2 --generator vaultwarden-admin --flake path:.
```

Retrieve the token when admin access is needed:

```bash
clan vars get lab-2 vaultwarden-admin/token --flake path:.
```

Use this token, not the Argon2id hash in the `environment` file, when signing
into the admin interface. Keep it secret. Rotating it requires regenerating the
var, deploying, and restarting Vaultwarden.

## Deploy

Confirm that `192.168.1.105` is unused and outside DHCP allocations, then run:

```bash
nix flake check path:. --no-build
clan vars generate lab-2 --generator vaultwarden-admin --flake path:.
clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
```

The explicit target builds on `lab-2` and avoids relying on LAN DNS. Ensure new
files are included in the flake source before deploying. The shared
`storage/containers` dataset must already exist; no additional dataset or Disko
declaration is needed.

If the persistent Tailscale state has not been initialized, authenticate the
node interactively and then start Serve:

```bash
sudo nixos-container run vaultwarden -- tailscale up --hostname=vaultwarden
sudo nixos-container run vaultwarden -- systemctl restart \
  tailscale-serve-vaultwarden.service
```

Open the authentication URL printed by `tailscale up`. Existing state reconnects
automatically and does not need this step.

## Operations

Check the container and its services:

```bash
sudo systemctl status container@vaultwarden.service
sudo nixos-container run vaultwarden -- systemctl --failed
sudo nixos-container run vaultwarden -- systemctl status \
  vaultwarden.service tailscaled.service tailscale-serve-vaultwarden.service \
  backup-vaultwarden.timer
sudo nixos-container run vaultwarden -- tailscale status
sudo nixos-container run vaultwarden -- tailscale serve status
```

From a Tailscale-connected client, verify HTTPS:

```bash
curl -I https://vaultwarden.toyger-bass.ts.net/
```

Check the loopback-only HTTP listener and SMTP relay connectivity from inside
the container. The application should not respond on `192.168.1.105:8222`.

Run an application backup manually:

```bash
sudo nixos-container run vaultwarden -- systemctl start backup-vaultwarden.service
sudo nixos-container run vaultwarden -- sqlite3 \
  /var/backup/vaultwarden/db.sqlite3 'PRAGMA integrity_check;'
```

The expected integrity-check result is `ok`.

## Restore an external SQLite backup

A complete backup should include `db.sqlite3`, `attachments/`, `sends/`,
`rsa_key.*`, and optionally `config.json`. A personal Bitwarden JSON or CSV
export is not a full server backup.

Restore into the same Vaultwarden version that created the backup, then upgrade.
First verify a standalone SQLite backup and stop the container:

```bash
sqlite3 /path/to/restore/db.sqlite3 'PRAGMA integrity_check;'
sudo systemctl stop container@vaultwarden.service
```

Preserve the current data and create an empty destination:

```bash
sudo mv \
  /storage/containers/vaultwarden/data \
  "/storage/containers/vaultwarden/data.before-restore-$(date +%Y%m%d-%H%M%S)"
sudo install -d -o 10004 -g 10004 -m 0700 \
  /storage/containers/vaultwarden/data
```

Restore the full directory and remove sidecars when the backup contains a
standalone database produced by SQLite `.backup`, `VACUUM INTO`, or the
Vaultwarden backup service:

```bash
sudo rsync -a /path/to/restore/ /storage/containers/vaultwarden/data/
sudo rm -f \
  /storage/containers/vaultwarden/data/db.sqlite3-shm \
  /storage/containers/vaultwarden/data/db.sqlite3-wal
sudo chown -R 10004:10004 /storage/containers/vaultwarden/data
sudo chmod -R go-rwx /storage/containers/vaultwarden/data
sudo systemctl start container@vaultwarden.service
```

A stale WAL can corrupt a standalone restored database. If instead the backup
is a raw copy that intentionally includes a matching `db.sqlite3-wal`, restore
the database and WAL as a pair and do not mix either with another backup.

Verify account login, client synchronization, vault items, attachments, Sends,
and organizations before deleting the preserved data or external backup.

## Account setup and access control

Open `https://vaultwarden.toyger-bass.ts.net/admin`, authenticate with the
generated token, send an SMTP test, and invite the first administrator. Accept
the invitation while connected to Tailscale, then enable 2FA and test an actual
Bitwarden client.

Restrict access to the node and TCP port 443 with tailnet ACLs as needed. Do not
enable Tailscale Funnel. To disable HTTPS access without deleting Vaultwarden or
Tailscale state:

```bash
sudo nixos-container run vaultwarden -- tailscale serve --https=443 off
```

Restart `tailscale-serve-vaultwarden.service` to enable it again. Restoring
Vaultwarden data does not require restoring Tailscale state, but preserving the
Tailscale identity keeps the existing node URL.
