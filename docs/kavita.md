# Kavita on `lab-2`

Kavita 0.9.2 runs in the native NixOS container named `kavita` at
`192.168.1.108/24` on `lab-2`. It is LAN-only and tailnet-only: no public
hostname and no Cloudflare Tunnel.

0.9.2 includes the CVE-2026-47202 fix (pre-auth account takeover, fixed in
0.9.0.2). It is pinned in `packages/kavita/` ahead of the clan nixpkgs
(nixos-26.05, which ships 0.9.0.2), and passed as `services.kavita.package`.
Non-OIDC users are logged out once on first start after the upgrade.

## Access

| Where | Address | Notes |
| --- | --- | --- |
| LAN | `http://kavita.lan:5000` (`http://192.168.1.108:5000`) | Static dnsmasq host record on OPNsense (`host=kavita`, `domain=lan`, `ip=192.168.1.108`); firewall opened on `br0` (container `eth0`) only |
| Tailnet | `https://kavita.toyger-bass.ts.net` | Tailscale Serve on port 443, origin `http://127.0.0.1:5000` only |
| Public internet | — | Tailscale Funnel is not enabled |

Tailscale uses userspace networking inside the container, so no TUN device or
`NET_ADMIN` is needed. Kavita listens on both `127.0.0.1` (tailnet origin) and
`192.168.1.108` (LAN).

## Storage

`lab-1` owns all Kavita data. `lab-1` exports its `storage/books` dataset
(`/storage/books`) over NFS to `192.168.1.51` (lab-2) only, read/write.
`lab-2` mounts it at `/storage/books`; the container bind-mounts:

| Host path (lab-1) | Container path | Purpose |
| --- | --- | --- |
| `/storage/books/kavita/data` | `/var/lib/kavita` | Kavita state and database |
| `/storage/books/kavita/library` | `/library` | Books, comics, and other media |

Add libraries in the Kavita web UI pointing at `/library`. The directories are
owned by UID/GID `10006` on both hosts, so ownership stays consistent across
the NFS mount and the container (`privateUsers = "no"`).

`lab-2`'s own `storage/containers` dataset holds only the Tailscale node
identity:

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/storage/containers/kavita/tailscale` | `/var/lib/tailscale` | Tailscale identity and Serve configuration |

If `lab-1` is down, Kavita's data is unavailable too. The `storage/books`
dataset is auto-snapshotted and included in the nightly `lab-1` Restic backup.

## SMB access

The Kavita library is also shared over SMB on `lab-1`, so files can be dropped
in over the network without SSH:

```text
\\192.168.1.50\books
```

Use the `christopher` account and retrieve its dedicated SMB password with:

```bash
clan vars generate lab-1 --generator samba-christopher --flake path:.
clan vars get lab-1 samba-christopher/password --flake path:.
```

Samba accepts LAN connections on TCP 445 only (firewall opened on `br0`),
with no guest access and NetBIOS disabled, matching the `lab-2` share. Files
are created with group `kavita` and mode `0660`, folders `0770`, so the
Kavita service user can read them. Only the library folder is shared; the
Kavita state in `/storage/books/kavita/data` is not.

## Generate the token key

Kavita requires a secret `TokenKey` of at least 512 bits. Generate it before
deploying:

```bash
clan vars generate lab-2 --generator kavita-token --flake path:.
```

It is bound read-only into the container at `/run/secrets/kavita-tokenKey`
and loaded as a systemd credential. Never put it in the Nix store.

## Deploy

Create the `storage/containers` dataset on `lab-2` first (disko does not
provision datasets during a rebuild), then deploy `lab-1` (NFS export) before
`lab-2`:

```bash
ssh root@192.168.1.51 'sudo zfs create -o mountpoint=/storage/containers -o com.sun:auto-snapshot=true storage/containers'
nix flake check path:. --no-build
clan vars generate lab-2 --generator kavita-token --flake path:.
clan machines update lab-1 --flake path:. --target-host root@192.168.1.50
clan machines update lab-2 --flake path:. --target-host root@192.168.1.51
```

Confirm `192.168.1.108` is unused and outside DHCP allocations before the
first deploy; the inventory check only covers addresses in
`modules/network.nix`.

## First run

If the Tailscale state has not been initialized, authenticate once:

```bash
sudo nixos-container run kavita -- tailscale up --hostname=kavita
sudo nixos-container run kavita -- systemctl restart tailscale-serve-kavita.service
```

Open the authentication URL printed by `tailscale up`. Existing state
reconnects automatically.

Then open `http://192.168.1.108:5000` (or the tailnet URL) and create the
first admin user in the web UI. Add a library pointing at `/library`.

## Operations

```bash
sudo systemctl status container@kavita.service
sudo nixos-container run kavita -- systemctl --failed
sudo nixos-container run kavita -- systemctl status kavita.service tailscaled.service tailscale-serve-kavita.service
sudo nixos-container run kavita -- tailscale status
sudo nixos-container run kavita -- tailscale serve status
curl -I http://192.168.1.108:5000/
```

Disable tailnet HTTPS access without deleting state:

```bash
sudo nixos-container run kavita -- tailscale serve --https=443 off
```

Restart `tailscale-serve-kavita.service` to enable it again.

Removing the container declaration does not destroy its data, the
`storage/containers` dataset, or the `storage/books/kavita` directories.
