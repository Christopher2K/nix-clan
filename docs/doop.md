# Doop on `lab-2`

Doop 0.21.0 runs in the native NixOS container named `doop` at
`192.168.1.114/24`. The package is built from the pinned upstream release in
`packages/doop.nix`; it includes the web app, API, WebSocket server, MCP server,
PostgreSQL, and Chromium rendering support.

Cloudflare Tunnel provides HTTPS access at `https://doop.coollab.dev` and
proxies to Doop on `127.0.0.1:4400`. The application port is not exposed
directly to the LAN or public internet, and no router forwarding is required.
The dashboard-managed tunnel's origin is `http://localhost:4400`.

## Accounts and agents

Email/password signup uses the existing SMTP relay at `192.168.1.112:25`.
New accounts must verify their email address. The service is publicly reachable
through Cloudflare; use Cloudflare Access or Doop's `SIGNUP_EMAIL_DOMAINS`
setting if registration should be restricted.

Connect an MCP-capable agent to:

```text
https://doop.coollab.dev/mcp
```

For example:

```bash
claude mcp add --transport http doop https://doop.coollab.dev/mcp
```

The first connection opens the OAuth approval page. MCP agents use their own
model subscription and need no API key on the server. The built-in Doop Agent
uses the model account each user connects in Settings; no server-paid agent tier
is configured.

## Persistent storage

The shared `storage/containers` ZFS dataset holds all service state:

| Host path | Container path | Purpose |
| --- | --- | --- |
| `/storage/containers/doop/data` | `/var/lib/doop` | Uploaded images, fonts, imported assets, and other application data |
| `/storage/containers/doop/postgresql` | `/var/lib/postgresql` | Accounts, canvases, designs, and application database |

Doop uses fixed UID/GID `10005`; PostgreSQL uses the NixOS UID/GID `71`.
ZFS snapshots are not an independent backup. Back up both PostgreSQL and
`/var/lib/doop/data` to an encrypted off-host destination.

Create a database dump with:

```bash
sudo nixos-container run doop -- sudo -u postgres pg_dump doop \
  > "doop-$(date +%F).sql"
```

## Generate secrets

The `doop-auth` generator creates a random Better Auth secret and a separate
AES-256 key used to encrypt connected model credentials and integration tokens:

```bash
clan vars generate lab-2 --generator doop-auth --flake path:.
```

Keep these secrets stable. Replacing the auth secret signs out every user and
agent. Replacing the encryption key without retaining the old key makes stored
credentials unreadable and requires users to reconnect them.

## Deploy

Confirm that `192.168.1.114` is unused and outside DHCP allocations, then run:

```bash
nix flake check path:. --no-build
clan vars generate lab-2 --generator doop-auth --flake path:.
clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
```

The shared `storage/containers` dataset must already exist. The first build
compiles Doop and its frontend on `lab-2` and can take some time.

Create the public hostname in Cloudflare and set its origin to
`http://localhost:4400`. Store the dashboard connector token with:

```bash
clan vars generate lab-2 --generator cloudflared-doop --flake path:.
```

The existing restored instance uses the same connector token as the previous
Proxmox deployment, preserving `doop.coollab.dev` without DNS changes.

## Operations

Check the container and its services:

```bash
sudo systemctl status container@doop.service
sudo nixos-container run doop -- systemctl --failed
sudo nixos-container run doop -- systemctl status \
  doop.service postgresql.service cloudflared-tunnel-coollab-doop.service
sudo nixos-container run doop -- curl --fail http://127.0.0.1:4400/healthz
```

Verify public HTTPS with:

```bash
curl -I https://doop.coollab.dev/
```

Read application logs with:

```bash
sudo nixos-container run doop -- journalctl -u doop.service -n 100 --no-pager
```

## Upgrade Doop

Doop is pinned in `packages/doop.nix`. Back up PostgreSQL and
`/var/lib/doop/data` before upgrading because new releases can run database
migrations.

1. Update `version` and the version mentioned at the top of this document.
2. Fetch the source hash for the new release, replacing the example version:

   ```bash
   nix store prefetch-file --unpack --json \
     https://github.com/doop-design/doop/archive/refs/tags/v0.22.0.tar.gz
   ```

   Put the returned hash in the release's `src` block.
3. Temporarily set `bunDeps.hash` to `lib.fakeHash`, then calculate the new
   dependency hash:

   ```bash
   nix build --impure --no-link --print-build-logs --expr '
     let
       flake = builtins.getFlake (toString ./.);
       pkgs = flake.inputs.nixpkgs-immich.legacyPackages.aarch64-darwin;
     in
       (pkgs.callPackage ./packages/doop.nix { }).bunDeps
   '
   ```

   The expected hash mismatch reports `got: sha256-...`. Use that value as the
   new `bunDeps.hash`. On a Linux machine, replace `aarch64-darwin` with
   `x86_64-linux`.
4. Validate and deploy:

   ```bash
   nix flake check path:. --no-build
   clan machines update lab-2 --flake path:. --target-host root@192.168.1.13
   ```

The deployment builds Doop on `lab-2`, and migrations run automatically at
startup. Do not regenerate `doop-auth`: its secrets must remain stable so
sessions and connected model credentials keep working.
