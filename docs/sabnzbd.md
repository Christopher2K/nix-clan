# SABnzbd on `lab-1`

SABnzbd 5.2.0 (pinned, package only, from `nixpkgs-immich`) runs in a native
NixOS container named `sabnzbd` at `192.168.1.118/24` on `lab-1`, using the
NixOS `services.sabnzbd` module. It is the Usenet downloader for the
`arr` stack: Prowlarr finds releases, SABnzbd fetches them from a Usenet
provider, and Sonarr/Radarr import them from `/media`.

## Access

| Where | Address | Notes |
| --- | --- | --- |
| LAN | `http://sabnzbd.lan:8080` (`http://192.168.1.118:8080`) | Static dnsmasq host record on OPNsense (`host=sabnzbd`, `domain=lan`, `ip=192.168.1.118`), resolved through AdGuard and dnsmasq |
| Tailnet | `https://sabnzbd.toyger-bass.ts.net` | Tailscale Serve on port `443` with HTTPS, origin `http://127.0.0.1:8080` |
| Public internet | — | Tailscale Funnel and router port forwarding are not enabled |

`allowConfigWrite = true`, so settings changed in the web UI (provider
servers, categories) persist across redeploys.

## Storage, users, and permissions

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/storage/containers/sabnzbd/data` | `/var/lib/sabnzbd` | SABnzbd config and state |
| `/storage/media` | `/media` | Download and library root |
| `/storage/containers/sabnzbd/tailscale` | `/var/lib/tailscale` | Tailscale node identity and Serve config |

Runs as UID `1000` (`christopher`), group `jellyfin` (`10007`), with
`PrivateUsers` forced off and `UMask 0002`, matching Radarr/Sonarr/Bazarr.
Completed downloads force `0775` directories and `0664` files (`permissions =
"0775"`), because unpackers can ignore the service umask and leave imported
movies unreadable by Jellyfin.

## First run

1. Generate no secrets yet: the provider account (e.g. Newshosting) is added
   by hand in the web UI under Config → Servers, along with its username and
   password.
2. Deploy `lab-1` only:

   ```bash
   clan machines update lab-1 --flake path:. --target-host root@192.168.1.50
   ```

3. Verify the container and web UI:

   ```bash
   sudo nixos-container run sabnzbd -- systemctl --failed
   sudo nixos-container run sabnzbd -- systemctl status sabnzbd.service
   curl -I http://192.168.1.118:8080/
   ```

4. Authenticate Tailscale once inside the container, then restart Serve:

   ```bash
   sudo nixos-container run sabnzbd -- tailscale up --hostname=sabnzbd
   sudo nixos-container run sabnzbd -- systemctl restart tailscale-serve-sabnzbd.service
   ```

5. In Prowlarr, add SABnzbd as a download client
   (`http://192.168.1.118:8080`, API key from SABnzbd Config → General),
   then add it as a download client in Sonarr and Radarr. Use download
   directories on `/media` (same ZFS dataset as the library roots) so
   imports hardlink instead of copying.
