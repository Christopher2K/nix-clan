# Executor on `lab-2`

Executor 2.0.0-beta.79 runs in the native NixOS container named `executor` at
`192.168.1.115/24`. The outer container uses Podman to run the pinned official
`ghcr.io/usefulsoftwareco/executor-selfhost` OCI image. Executor includes its
embedded PGlite database, application runtime, API, dashboard, and MCP server.

Cloudflare Tunnel provides HTTPS access at `https://executor.coollab.dev` and
proxies to `http://127.0.0.1:4400`. The application port is not exposed
directly to the LAN or public internet. Connect MCP clients to
`https://executor.coollab.dev/mcp`.

## Persistent storage

The shared `storage/containers` ZFS dataset holds all application state:

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/storage/containers/executor/data` | `/var/lib/executor` → OCI `/app/data` | PGlite database, app source and builds, generated authentication and encryption keys, repositories, and runtime data |

The beta.79 image runs as root. Only one Executor process may use the data
directory at a time. The source Proxmox LXC stays stopped after cutover to avoid
split-brain writes.

PGlite must be stopped before copying its data directory for a consistent
backup. Keep the previous image and an encrypted off-host copy of the entire
data directory for rollback. ZFS snapshots are not an independent backup.

## Cloudflare token

The migrated instance reuses the source connector token. For a fresh deployment,
create the public hostname in Cloudflare, set its origin to
`http://127.0.0.1:4400`, and store the dashboard connector token with:

```bash
clan vars generate lab-2 --generator cloudflared-executor --flake path:.
```

## Deploy

```bash
nix flake check path:. --no-build
clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
```

The shared `storage/containers` dataset must already exist. The first start
pulls the official image from GHCR. Initial database startup can take several
minutes on slow storage.

## Operations

Check the container, OCI service, and tunnel:

```bash
sudo systemctl status container@executor.service
sudo nixos-container run executor -- systemctl --failed
sudo nixos-container run executor -- systemctl status \
  podman-executor.service cloudflared-tunnel-coollab-executor.service
sudo nixos-container run executor -- podman ps
sudo nixos-container run executor -- curl --fail http://127.0.0.1:4400/health
```

Verify public HTTPS with:

```bash
curl --fail https://executor.coollab.dev/health
```

Read application and tunnel logs with:

```bash
sudo nixos-container run executor -- journalctl \
  -u podman-executor.service -n 100 --no-pager
sudo nixos-container run executor -- journalctl \
  -u cloudflared-tunnel-coollab-executor.service -n 100 --no-pager
```

## Upgrade Executor

Review the upstream release notes and stop Executor to make a consistent backup
of `/var/lib/executor` before upgrading. Update the image tag in
`machines/lab-2/containers/executor.nix` and the version at the top of this
document, then validate and deploy:

```bash
nix flake check path:. --no-build
clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
```

The OCI runtime uses `--cgroups=disabled` because it runs inside the native
NixOS container. There is no per-container cgroup memory limit. The service uses
the upstream-recommended `always` restart policy and a 40-second stop grace.
