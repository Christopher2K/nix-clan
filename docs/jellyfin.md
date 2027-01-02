# Jellyfin on `lab-2`

Jellyfin runs in the native NixOS container named `jellyfin` at
`192.168.1.109/24` on `lab-2` (module `services.jellyfin`, hardware transcoding
via VA-API on Intel Quick Sync). There is no public internet hostname and no
Cloudflare Tunnel.

## Access

| Where | Address | Notes |
| --- | --- | --- |
| LAN | `http://jellyfin.lan:8096` (`http://192.168.1.109:8096`) | `jellyfin.lan` is a static dnsmasq host record on OPNsense (`host=jellyfin`, `domain=lan`, `ip=192.168.1.109`), resolved through AdGuard and dnsmasq |
| Tailnet | `https://jellyfin.toyger-bass.ts.net` | Tailscale Serve on port 443 with HTTPS, origin `http://127.0.0.1:8096` |
| Tailnet | `https://jellyfin.coollab.dev` | `coollab-https` on `lab-1` proxies to `http://192.168.1.109:8096`; split DNS points to the proxy's Tailscale address |
| Public internet | — | Tailscale Funnel is not enabled |

LAN discovery uses UDP `7359` on the container `eth0` only. DLNA (`1900`/`8920`)
and HTTPS-on-container (`8920`) are not opened.

## Storage and media

Media files stay on `lab-1`. `lab-1` exports `/storage/media` (`storage/media`
ZFS dataset) over NFS to `192.168.1.51` only, read-only:

```text
/storage/media 192.168.1.51(ro,no_subtree_check)
```

`lab-2` mounts it at `/storage/media` (`ro,async,noatime`), and the container
bind-mounts it read-only at `/media`. `container@jellyfin` has `after` and
`requires` on `storage-media.mount`, so Jellyfin never starts against an empty
mount point. `/storage/media` is `2775` (`root:jellyfin`, setgid) on `lab-1`: group `jellyfin`
has write access for SMB (`force group = jellyfin`), while others keep `r-x` so
root-squashed NFS processes on `lab-2` can traverse the export root. New folders
inherit group `jellyfin` (`10007`); existing media placed outside SMB still needs
to be readable by group `jellyfin` or world-readable.

## SMB access

The media library is also shared read/write over SMB on `lab-1` for Christopher:

```text
\\192.168.1.50\media
```

It uses the same password as the `books` share (`samba-christopher` vars). Files
and directories created over SMB get group `jellyfin` (`force group = jellyfin`,
`0660` files / `0770` directories), so Jellyfin on `lab-2` can read them over
NFS. Port `445` is open on `br0` only (LAN).

| Path | Location | Purpose |
| --- | --- | --- |
| `/storage/containers/jellyfin/data` → `/var/lib/jellyfin` | `lab-2` local ZFS (`storage/containers`, auto-snapshotted) | Jellyfin database, config, metadata |
| `/storage/containers/jellyfin/cache` → `/var/cache/jellyfin` | `lab-2` local ZFS | Cache and transcode scratch |
| `/storage/containers/jellyfin/tailscale` → `/var/lib/tailscale` | `lab-2` local ZFS | Tailscale node identity and Serve config |
| `/storage/media` → `/media` | NFS from `lab-1`, read-only | Movies and TV library |

Jellyfin state lives on `lab-2` and is **not** in `lab-1`'s nightly Restic backup
(which backs up `lab-1` datasets to `lab-2`). `lab-2` snapshots cover
`storage/containers` locally; off-host backup of Jellyfin state is not yet
configured.

UID/GID `10007` (jellyfin) and GID `303` (`render`) are shared across host and
container (`privateUsers = "no"`, and Jellyfin's systemd `PrivateUsers` is forced
to `false` so the 1:1 mapping holds). Only `/dev/dri/renderD128` is allowed via
`containers.jellyfin.allowedDevices`; `forceEncodingConfig = true` makes NixOS
the source of truth for `encoding.xml`.

## First run

1. Deploy `lab-1` first (adds the NFS export and `/storage/media` permissions),
   then `lab-2`:

   ```bash
   clan machines update lab-1 --flake path:. --target-host root@192.168.1.50
   clan machines update lab-2 --flake path:. --target-host root@192.168.1.51
   ```

2. Check that the NFS mount and GPU device are present before starting playback:

   ```bash
   sudo nixos-container run jellyfin -- findmnt /media
   sudo nixos-container run jellyfin -- ls -l /dev/dri/renderD128
   sudo nixos-container run jellyfin -- systemctl status jellyfin.service tailscaled.service
   ```

3. Authenticate Tailscale inside the container once and enable Serve:

   ```bash
   sudo nixos-container run jellyfin -- tailscale up --hostname=jellyfin
   sudo nixos-container run jellyfin -- systemctl restart tailscale-serve-jellyfin.service
   sudo nixos-container run jellyfin -- tailscale serve status
   ```

   Open the login URL printed by `tailscale up`. Existing state reconnects
   automatically. `https://jellyfin.toyger-bass.ts.net` then proxies to
   `http://127.0.0.1:8096`.

4. Open `http://jellyfin.lan:8096` (or the tailnet HTTPS URL), create the admin
   user, and add libraries under `/media` (configure library subfolders in Jellyfin
   to match the actual layout on `/storage/media`). Hardware transcoding is
   preconfigured for VA-API (`/dev/dri/renderD128`); verify an actual transcode in
   Jellyfin's dashboard during playback.

## Operations

```bash
sudo systemctl status container@jellyfin.service
sudo nixos-container run jellyfin -- systemctl --failed
sudo nixos-container run jellyfin -- journalctl -u jellyfin.service -n 100 --no-pager
curl -I http://192.168.1.109:8096/
dig @192.168.1.1 jellyfin.lan +short
```
