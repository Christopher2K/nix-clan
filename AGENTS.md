# Coollab agent guide

Nix/Clan configuration for one stateful NixOS host, `lab-1`; this is not an application repository. There is no test suite or CI. Prefer evaluation and targeted builds over deploying to verify changes.

## Commands

```bash
devenv shell                        # shell with the Clan CLI
nix flake check path:. --no-build   # baseline validation after Nix changes
nix build .#nixosConfigurations.lab-1.config.system.build.toplevel
clan vars generate lab-1 --generator <generator> --flake path:.
clan machines update lab-1 --flake path:. --target-host root@192.168.1.50
```

For automatic shell activation, install the `devenv hook` in your shell and run `devenv allow` once in this checkout.

Use `path:.` for validation and deployment so new, not-yet-tracked files are included in the flake source. The explicit target builds on `lab-1` and avoids depending on LAN DNS from the macOS admin machine. Deployment changes the live host; do not use it as a routine check.

## Configuration map

- `flake.nix` delegates NixOS configuration to `clan-core`; `clan.nix` owns Clan machine inventory, tags, users, and SSH access. Each machine's `configuration.nix` imports its host services and storage modules. On `lab-1`, new container/VM files must be imported there.
- `modules/network.nix` is the authoritative inventory for addresses, hostnames, gateway, DNS, and VM MACs. Reference it instead of copying values into service modules. Keep allocated addresses stable; static services/VMs use `192.168.1.100`–`.199`. Evaluation asserts that host and service addresses are unique. See `docs/network.md` before allocating an address.
- Native containers use `modules/containers.nix` (`mkBridgeContainer`). The outer definition owns networking, bind mounts, and lifecycle; its nested `config` owns users, firewall, and services. OmniRoute and Executor additionally run Podman inside their native containers, so distinguish these two container layers.
- Container state normally lives in ordinary per-service directories on the shared `/storage/containers` dataset, not new per-service datasets. With `privateUsers = "no"`, numeric UIDs/GIDs are identical on host and in the container; coordinate fixed IDs on both sides. Opening a firewall port does not change a service's listen address.
- Generate secrets with Clan vars and bind only the required files read-only. Never put plaintext secrets in Nix expressions, docs, or the Nix store. A secret path evaluating to `/no-such-path` means its generator has not run. Generator-specific commands are in `docs/<service>.md`.
- Immich deliberately uses both packages and its NixOS module from `inputs.nixpkgs-immich`; the rest of the host follows Clan's nixpkgs. Preserve that split when updating Immich.
- When changing a pinned service/package version, update its corresponding `docs/<service>.md` version and follow its upgrade procedure. Doop also has separate source and Bun dependency hashes; see `docs/doop.md`.

## Service naming

- Every service must have a `<service>.coollab.dev` hostname, using `coollab-https` for tailnet-only access or Cloudflare Tunnel for public access. Configure the corresponding DNS records and verify HTTPS when adding or changing a service.

## Stateful infrastructure hazards

- Disko declarations do **not** provision disks or ZFS datasets during `nixos-rebuild` or `clan machines update`. Create/change live ZFS state before activating configuration that mounts it. Use only Disko `format,mount` for routine data changes, never `destroy,format,mount` on a populated pool. Generated `machines/*/disko.nix` files are OS-disk configuration; changing them requires wiping/reinstalling. Data-only configurations are separately exposed as `diskoConfigurations."lab-1-data"` and `diskoConfigurations."lab-2-data"`. See `docs/zfs.md` and `docs/backups.md`.
- NixVirt `domains`, `pools`, and `networks` lists are authoritative: omitted objects can be undefined. Domain-definition changes, including QEMU/OVMF store-path changes, can power off and recreate a running VM. QCOW2 disks, NVRAM, installed guests, and application data remain external state. See `docs/vms.md` before changing or removing libvirt objects.
- Removing container/VM configuration does not remove persistent directories, secrets, datasets, or guest disks. NixOS rollback also does not undo application database migrations. Read the relevant service document before upgrades, restores, or deletion.

`docs/containers.md` and `docs/vms.md` contain the canonical implementation patterns; the other service documents contain required secret generation, backup, upgrade, and verification steps.
