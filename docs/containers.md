# Native NixOS containers

This guide describes the native NixOS container pattern used on `lab-1`. The
working examples are `machines/lab-1/containers/omniroute.nix` and
`machines/lab-1/containers/nextcloud.nix`; reusable helpers live in
`modules/containers.nix`.

A container has two configuration layers:

- The outer `containers.<name>` definition controls startup, networking, and
  bind mounts.
- The nested `config` controls the container's users, firewall, DNS, and
  services.

The container name is not necessarily its public service name. For example,
the container `nextcloud` serves `https://cloud.coollab.dev`.

## Minimal container

Register the service and allocate its address in `modules/network.nix` first, following
the [network inventory guide](network.md). Then reference that entry from the
container module:

```nix
{ config, lib, ... }:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.example;
in
containerLib.mkBridgeContainer {
  name = "example";
  localAddress = "${service.address}/${toString network.lan.prefixLength}";
  machineHostName = service.machineHostName;
  stateVersion = config.system.stateVersion;

  config = {
    networking.firewall.allowedTCPPorts = [
      80
      443
    ];

    services.caddy = {
      enable = true;
      extraConfig = ''
        :80 {
          respond "Hello World!" 200
        }
      '';
    };
  };
}
```

Import the file from `machines/lab-1/configuration.nix`:

```nix
{
  imports = [
    ./containers/example.nix
  ];
}
```

The helper supplies networking, DNS, startup, and state-version defaults. The
service remains explicit in the container's `config`.

## `mkBridgeContainer` defaults

| Setting | Default | Purpose |
| --- | --- | --- |
| `autoStart` | `true` | Starts with the host |
| `privateNetwork` | `true` | Gives the container its own network namespace |
| `privateUsers` | `"no"` | Keeps host/container UID mappings predictable |
| `hostBridge` | `"br0"` | Uses the existing LAN bridge |
| `machineHostName` | Container name | Sets the machine hostname inside the container |
| `bindMounts` | `{ }` | Exposes no host paths by default |
| `useDHCP` | `false` | Uses the supplied static address |
| `useHostResolvConf` | `false` | Avoids inheriting an unusable host resolver file |
| `services.resolved.enable` | `true` | Provides working DNS inside the container |
| Gateway and nameservers | `network.lan` values | Uses the centrally defined LAN settings |
| Firewall | Enabled; SSH plus explicitly allowed ports | Limits inbound access to required services |
| Container SSH | Enabled with the admin key; passwords disabled | Key-only remote administration |
| `stateVersion` | Inherited from the host | Prevents accidental state-version changes |

Defaults are merged with the supplied `config`, which can override them.
Opening an application port is always explicit.

Every container enables SSH with the admin public key. Root login is restricted
to keys, and password and keyboard-interactive authentication are disabled.
Connect with `ssh root@<container-ip>` or use `nixos-container root-login` from
the host.

## Networking

The important outer settings are:

```nix
{
  privateNetwork = true;
  hostBridge = "br0";
  localAddress = "${service.address}/${toString network.lan.prefixLength}";
}
```

Choose an unused LAN address and register it in `modules/network.nix`. Avoid conflicts
with DHCP allocations, other machines, and devices not managed by this
repository.

The helper configures the container's gateway and nameservers from
`network.lan`. It also enables `systemd-resolved` and disables host `resolv.conf`
inheritance. Both settings are required for reliable DNS in this setup.

Firewall rules and service listeners are separate:

- `networking.firewall.allowedTCPPorts` permits traffic.
- The application must also listen on the expected interface.

For example, an HTTP service available only on the LAN should listen on the
container's LAN address, while a tunnel-only origin can listen on `127.0.0.1`.

## Persistent storage

Use the shared `storage/containers` ZFS dataset with ordinary directories per
service. This avoids creating a new dataset and systemd mount unit for every
application.

Create the shared dataset once, before activating its mount unit:

```bash
sudo zfs create \
  -o mountpoint=/storage/containers \
  -o com.sun:auto-snapshot=true \
  storage/containers
```

Then request directories through the container helper:

```nix
containerLib.mkBridgeContainer {
  name = "example";
  localAddress = "${service.address}/${toString network.lan.prefixLength}";
  machineHostName = service.machineHostName;
  stateVersion = config.system.stateVersion;

  storage.directories = [
    {
      path = "data";
      uid = 10003;
      gid = 10003;
      mode = "0750";
    }
  ];

  bindMounts."/var/lib/example" = {
    hostPath = "/storage/containers/example/data";
    isReadOnly = false;
  };

  config = {
    # Application configuration
  };
}
```

This creates:

```text
/storage/containers/example/data → /var/lib/example
```

It also adds `after` and `requires` dependencies on
`storage-containers.mount`, preventing the container from starting before its
persistent state is available.

`mkContainerStorage` is also exported by `modules/containers.nix` for host-side
use, but normally `mkBridgeContainer` invokes it automatically through
`storage.directories`.

### UID and GID mappings

With `privateUsers = "no"`, numeric UIDs and GIDs have the same meaning on the
host and in the container. Use fixed values and create any required host user
or group so ownership remains understandable.

Do not casually reuse NixOS-managed service IDs. For example, the NixOS
PostgreSQL module assigns UID/GID `71`, so the host bind mount uses that same
mapping rather than a custom ID.

Only bind-mount paths the application actually needs. Use `isReadOnly = true`
for inputs and secrets, and `false` for writable application state.

## Secrets

Generate service secrets with Clan vars and reference their `.path`. Do not put
plaintext secrets in Nix expressions, documentation, or the Nix store.

Example generator for a random initial password:

```nix
clan.core.vars.generators.example-admin = {
  files.admin-password = {
    secret = true;
    mode = "0400";
  };

  runtimeInputs = [ pkgs.openssl ];
  script = "openssl rand -hex 32 > \"$out/admin-password\"";
};
```

Generate it before deployment:

```bash
clan vars generate lab-1 --generator example-admin
```

Bind only that file into the container:

```nix
bindMounts."/run/secrets/example-admin-password" = {
  hostPath = config.clan.core.vars.generators.example-admin.files.admin-password.path;
  isReadOnly = true;
};
```

The application can then read `/run/secrets/example-admin-password`. Prefer
systemd `LoadCredential` when the service supports it, especially for dynamic
service users.

A secret path evaluating to `/no-such-path` means the corresponding vars have
not been generated yet.

## Cloudflare Tunnel

The Nextcloud container demonstrates a dashboard-managed tunnel:

- Create the public hostname in Cloudflare.
- Copy the connector token into a Clan vars generator.
- Run `cloudflared` in the same container as the application.
- Forward the tunnel to `http://127.0.0.1:80`.
- Keep the origin listener on loopback unless LAN access is also wanted.

No router forwarding is required. The tunnel provides the public HTTPS
endpoint while the local origin uses HTTP only over loopback.

See `containers.nextcloud.systemd.services.cloudflared-tunnel-coollab-nextcloud`
in `machines/lab-1/containers/nextcloud.nix` for the concrete `DynamicUser` and
`LoadCredential` pattern.

## Nextcloud example

The Nextcloud container combines:

- Nextcloud 35 with PostgreSQL and Redis.
- Persistent state under `/storage/containers/nextcloud`.
- A separate admin-password generator and Cloudflare-token generator.
- Nginx listeners on loopback and `192.168.1.102`.
- A Cloudflare Tunnel using a dashboard connector token.
- Fixed Nextcloud UID/GID `10001` and NixOS PostgreSQL UID/GID `71`.

Its host-level users, vars, and container definition are combined with
`lib.mkMerge`. Use the same pattern when a container needs additional host
configuration beyond what `mkBridgeContainer` returns.

## Deployment

1. Choose an unused container name.
2. Register the service and allocate its LAN address in `modules/network.nix`.
3. Create a file under `machines/lab-1/containers/`.
4. Import it from `machines/lab-1/configuration.nix`.
5. Create the shared ZFS dataset if it does not already exist.
6. Generate required secrets.
7. Validate the configuration:

   ```bash
   nix flake check --no-build
   ```

8. Deploy:

   ```bash
   clan machines update lab-1
   ```

9. Verify the container and its services:

   ```bash
   sudo systemctl status container@example.service
   sudo nixos-container root-login example
   sudo nixos-container run example -- systemctl --failed
   ```

## Operations

Enter a container:

```bash
sudo nixos-container root-login nextcloud
```

Run one command without an interactive login:

```bash
sudo nixos-container run nextcloud -- nextcloud-occ status
```

Inspect failures and logs:

```bash
sudo nixos-container run nextcloud -- systemctl --failed
sudo nixos-container run nextcloud -- journalctl -u nginx.service -n 100 --no-pager
```

Test an HTTP virtual host from the host:

```bash
curl -I -H 'Host: cloud.coollab.dev' http://192.168.1.102/
```

Removing a container declaration does not destroy its persistent directories,
secrets, or ZFS datasets. Stop the container first, then remove its
configuration. Delete persistent state only after a separate review.

## Troubleshooting

### `failed to mount /storage/...`

The dataset does not exist yet. Create it before activating the generated mount
unit. Adding a Disko declaration alone does not run Disko provisioning.

### DNS errors or `127.0.0.53:53: connection refused`

Ensure the container has both:

```nix
{
  networking.useHostResolvConf = false;
  services.resolved.enable = true;
}
```

### `The option ... has conflicting definition values`

Check for a service-managed UID/GID collision. Use the NixOS module's assigned
identity or explicitly coordinate it on both sides of the bind mount.

### The container responds on loopback but not on the LAN

Check both the firewall and the service's listen address. A loopback-only
listener is not reachable through the container's LAN address.

### The service redirects to an unexpected hostname

The local container hostname and public service hostname are separate. Check
application settings such as Nextcloud's `hostName`, `overwritehost`, and
`overwrite.cli.url`.

### A secret path is `/no-such-path`

Generate the corresponding Clan vars before deployment.

## Reuse and customization

`modules/containers.nix` exports two functions:

- `mkBridgeContainer`: container definition plus opinionated networking and
  lifecycle defaults.
- `mkContainerStorage`: host-side directory and mount-dependency generation.

Keep application-specific configuration in the container file. Add a new helper
only when another service repeats the same infrastructure pattern; avoid a
single large helper that hides application behavior.
