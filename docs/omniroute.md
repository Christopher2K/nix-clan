# OmniRoute on `lab-2`

OmniRoute 3.8.55 runs in the native NixOS container named `omniroute` at
`192.168.1.101/24`. The outer container uses Podman to run the pinned official
`cheaperinference/omniroute` OCI image.

Cloudflare Tunnel provides HTTPS access at `https://omniroute.coollab.dev`.
The tunnel's dashboard-managed origin is `http://192.168.1.101:20128`.
OmniRoute also accepts direct LAN connections on that address. Keep dashboard
login and API-key enforcement enabled.

## Persistent storage

The shared `storage/containers` ZFS dataset holds all application state:

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/storage/containers/omniroute/data` | `/var/lib/omniroute` → OCI `/app/data` | SQLite database, encrypted provider credentials, `.env`, OAuth state, call logs, and application backups |

The official image runs as UID/GID `1000`. Only one OmniRoute process may use
these SQLite files at a time.

Back up the entire data directory to an encrypted off-host destination. For a
consistent SQLite snapshot, use OmniRoute's snapshot tooling or SQLite's online
backup API rather than copying only `storage.sqlite` while the service is
running. ZFS snapshots are not an independent backup.

## Cloudflare token

To replace the connector token, create a token in Cloudflare and store it with:

```bash
clan vars set lab-2 cloudflared-omniroute/cloudflared-token --flake path:.
clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
```

The dashboard-managed origin must remain `http://192.168.1.101:20128`.

## Deploy

Confirm that `192.168.1.101` is unused, then run:

```bash
nix flake check path:. --no-build
clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
```

The shared `storage/containers` dataset must already exist. The first start
pulls the official image from Docker Hub.

## Operations

Check the container, OCI service, and tunnel:

```bash
sudo systemctl status container@omniroute.service
sudo nixos-container run omniroute -- systemctl --failed
sudo nixos-container run omniroute -- systemctl status \
  podman-omniroute.service cloudflared-tunnel-coollab-omniroute.service
sudo nixos-container run omniroute -- podman ps
sudo nixos-container run omniroute -- curl --fail http://127.0.0.1:20128/healthz
```

Verify public HTTPS with:

```bash
curl --fail https://omniroute.coollab.dev/healthz
```

Read application and tunnel logs with:

```bash
sudo nixos-container run omniroute -- journalctl \
  -u podman-omniroute.service -n 100 --no-pager
sudo nixos-container run omniroute -- journalctl \
  -u cloudflared-tunnel-coollab-omniroute.service -n 100 --no-pager
```

## Upgrade OmniRoute

Review the upstream release notes and back up `/var/lib/omniroute` before
upgrading. Later releases can change API-key rules, providers, and stored data
formats.

Update the immutable image tag in `machines/lab-2/containers/omniroute.nix` and
the version at the top of this document, then validate and deploy:

```bash
nix flake check path:. --no-build
clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
```

`OMNIROUTE_MEMORY_MB` is `8192`, providing headroom for coding-agent requests.
The OCI runtime uses `--cgroups=disabled` because it runs inside the native
NixOS container; there is no per-container cgroup memory limit. Monitor actual
memory use when changing concurrency or this heap ceiling.
