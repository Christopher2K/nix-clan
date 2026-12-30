# Virtual machines with NixVirt

This guide describes the libvirt/QEMU virtual-machine pattern used on `lab-1`.
The working example is `machines/lab-1/vm/haos.nix`; host-level virtualization
settings live in `machines/lab-1/virtualization.nix`.

The configuration has three layers:

- `virtualization.nix` enables libvirt and NixVirt and supplies machine-specific
  Cockpit settings.
- `modules/cockpit.nix` provides reusable Cockpit and libvirt D-Bus integration.
- `vm/<name>.nix` declares each domain, its virtual hardware, storage, and
  desired running state.

`configuration.nix` imports `virtualization.nix` and each VM declaration.

NixVirt is pinned to `v0.6.0` in `flake.nix`, with its `nixpkgs` input following
the system's input. `virtualization.nix` imports its NixOS module. NixVirt reconciles
these declarations with libvirt's `qemu:///system` connection. The domain
definition is declarative; the guest disk, UEFI variable store, installed OS,
and application data remain stateful.

## Minimal virtual machine

Register the VM's address, `machineHostName`, and `macAddress` in
`modules/network.nix` first. A VM can then start from NixVirt's Linux template
and override only what it needs:

```nix
{ inputs, lib, pkgs, ... }:

let
  network = import ../../../modules/network.nix;
  service = network.services.example;
  nixvirt = inputs.NixVirt;
  example = lib.recursiveUpdate (nixvirt.lib.domain.templates.linux {
    name = service.machineHostName;
    uuid = "6d7dd2ab-b0ff-4f1c-b150-e84b9242f7e0";
    vcpu.count = 2;
    memory = {
      count = 4;
      unit = "GiB";
    };
    storage_vol = {
      pool = "default";
      volume = "example.qcow2";
    };
    install_vol = "/storage/libvirt/images/installer.iso";
    bridge_name = "br0";
    net_iface_mac = service.macAddress;
  }) {
    os = {
      loader = {
        readonly = true;
        secure = false;
        type = "pflash";
        path = "${pkgs.OVMF.fd}/FV/OVMF_CODE.fd";
      };
      nvram = {
        template = "${pkgs.OVMF.fd}/FV/OVMF_VARS.fd";
        path = "/storage/libvirt/example.nvram";
      };
      boot = [
        { dev = "cdrom"; }
        { dev = "hd"; }
      ];
    };
  };
in
{
  virtualisation.libvirt.connections."qemu:///system".domains = [
    {
      definition = nixvirt.lib.domain.writeXML example;
      active = true;
    }
  ];
}
```

Import it from `machines/lab-1/configuration.nix`:

```nix
{
  imports = [
    ./vm/example.nix
  ];
}
```

Choose a new, stable UUID and MAC address. Do not copy the HAOS values. The
installer ISO is needed only during installation; remove `install_vol` and the
CD-ROM boot entry after installing the guest if they are no longer wanted.

The template supplies Q35, VirtIO storage and networking, a QEMU guest-agent
channel, and basic graphics. `lib.recursiveUpdate` adds UEFI
firmware and a persistent NVRAM path. NixVirt's XML generator can also describe
the domain directly when a template is not suitable.

## Storage pools and volumes

The HAOS declaration also shows the storage-pool and volume format:

```nix
virtualisation.libvirt.connections."qemu:///system".pools = [
  {
    definition = nixvirt.lib.pool.writeXML {
      name = "default";
      uuid = "2e991bf7-136b-4217-bf9a-c7706f1f34b0";
      type = "dir";
      target.path = "/storage/libvirt";
    };
    active = true;
    volumes = [
      {
        definition = nixvirt.lib.volume.writeXML {
          name = "example.qcow2";
          capacity = {
            count = 64;
            unit = "GB";
          };
          target.format.type = "qcow2";
        };
      }
    ];
  }
];
```

A domain in the same pool can then use:

```nix
storage_vol = {
  pool = "default";
  volume = "example.qcow2";
};
```

Keep only one declaration of a given libvirt pool. When adding another VM to an
existing pool, add its volume to that pool's `volumes` list rather than defining
a second pool with the same name or UUID. It is reasonable to move a shared pool
into `virtualization.nix` when multiple VM files need it.

Volumes are created only when missing. NixVirt does not overwrite an existing
volume or make its contents reproducible, and existing volumes omitted from the
list are ignored. Treat capacity changes, filesystem resizing, snapshots, and
disk replacement as separate storage operations.

## Persistent ZFS storage

VM files live on the shared `storage/libvirt` ZFS dataset, mounted at
`/storage/libvirt`. The dataset is declared in
`machines/lab-1/disko-data.nix`.

Create it once, before activating its mount unit:

```bash
sudo zfs create \
  -o mountpoint=/storage/libvirt \
  -o com.sun:auto-snapshot=false \
  storage/libvirt
```

Adding a Disko declaration does not run Disko provisioning during a rebuild.
Create the dataset before deployment, and never run Disko's destructive mode
against the populated pool.

Typical per-VM state is:

```text
/storage/libvirt/example.qcow2  # Guest disk
/storage/libvirt/example.nvram  # Mutable UEFI variables and boot state
```

Back up both files for a full cold VM backup. A Nix rebuild can recreate the
domain definition, but it cannot reconstruct either file.

## Networking

VMs attach directly to the host's existing LAN bridge:

```nix
{
  bridge_name = "br0";
  net_iface_mac = service.macAddress;
}
```

No libvirt NAT network is required. The guest configures its own address through
DHCP or its OS network settings; the host bridge and guest firewall are separate
concerns. Register the VM in `modules/network.nix` and use its `macAddress` in an
external DHCP reservation for the inventory's `address`. Configure the guest OS
hostname to match `machineHostName`; NixVirt's domain name alone does not set the
hostname inside the guest.

PCI addresses can matter to the guest. Linux interface names often include the
PCI slot, so moving a NIC can rename `enp5s0` to `enp1s0` and prevent an existing
NetworkManager profile from being applied. HAOS therefore pins its NIC to the
same PCI address it used under Incus and moves the memory-balloon device to a
free slot to avoid a collision.

Inspect generated and active addresses with:

```bash
sudo virsh dumpxml haos
```

Preserve PCI addresses during migrations, or update the guest's network
configuration deliberately.

## Running state and rebuilds

Each managed object accepts `active` and `restart`:

- `active = true` starts the domain when it is not running.
- `active = false` stops it; NixVirt uses an immediate destroy, not a graceful
  guest shutdown.
- `active = null` leaves the running state unmanaged.
- `restart = null`, the default, restarts only when the domain definition
  changes.
- `restart = true` forces a restart during reconciliation.
- `restart = false` prevents that restart.

An unchanged `active = true` domain does not reboot during `nixos-rebuild
switch`. Restarting `libvirtd` also leaves QEMU guests running. However, a
changed domain definition can cause NixVirt to power off and recreate the
running VM. Changes to generated QEMU or OVMF store paths can therefore cause a
restart even when CPU and memory settings are unchanged.

Shut down the guest cleanly before deploying a hardware-definition change when
possible. Set `virtualisation.libvirt.verbose = true` temporarily when diagnosing
why NixVirt considers a definition changed.

NixVirt's enabled `nixvirt.service` applies the requested state after `libvirtd`
starts, including at host boot. This is independent of the domain's displayed
libvirt `Autostart` setting.

**Managed lists are authoritative.** If `domains` is non-null, NixVirt undefines
libvirt domains omitted from the list. Networks and pools behave the same way.
Undefining a domain does not delete its disk, NVRAM, or TPM state. Include every
libvirt object intended to remain on the same connection, or leave the relevant
list null when managing it elsewhere.

## Cockpit

Cockpit and `cockpit-machines` provide the browser UI:

```text
https://192.168.1.50:9090/
```

The reusable `modules/cockpit.nix` enables Cockpit, `cockpit-machines`, and the
required libvirt D-Bus service and permissions. Machine configuration supplies
the allowed web origin, firewall access, and user groups. On `lab-1`,
`christopher` belongs to `libvirtd` and TCP port `9090` is allowed on `br0`.
Other machines can import the same module without inheriting that address or
firewall policy.

Use the **Virtual machines** page to inspect domains, access consoles, and
perform routine start/stop operations.

The embedded graphical console supports VNC rather than SPICE. HAOS therefore
uses VNC bound to `127.0.0.1`; Cockpit proxies it through the existing HTTPS
connection, so no VNC port needs to be exposed on the LAN. Changing an existing
VM between SPICE and VNC changes its domain definition and requires a planned
restart.

Persistent configuration belongs in the Nix declaration. Manual Cockpit changes
may be overwritten during the next NixVirt reconciliation.

## Deployment

1. Choose a unique VM name, stable UUID, MAC address, and resources.
2. Register its address, `machineHostName`, and `macAddress` in
   `modules/network.nix`.
3. Create `machines/lab-1/vm/<name>.nix`.
4. Import it from `machines/lab-1/configuration.nix`.
5. Create the shared ZFS dataset if it does not already exist.
6. Declare a new volume in an existing pool, or declare one new pool.
7. Supply an installer image or an existing guest disk.
8. Validate the configuration:

   ```bash
   nix flake check --no-build
   ```

9. Deploy:

   ```bash
   clan machines update lab-1
   ```

10. Inspect the result before installing or booting the guest:

    ```bash
    sudo systemctl status nixvirt.service
    sudo virsh list --all
    sudo virsh dumpxml example
    sudo virsh vol-info --pool default example.qcow2
    ```

11. Open the Cockpit console to install or configure the guest OS.

When introducing libvirt to a host with existing VMs, initially use `active =
false` until the disk and generated XML have been verified. Never run old and
new copies with the same MAC address or network identity simultaneously.

## Operations

List and inspect domains:

```bash
sudo virsh list --all
sudo virsh dominfo haos
sudo virsh domblklist haos
sudo virsh domifaddr haos --source agent
```

Start or request a graceful shutdown:

```bash
sudo virsh start haos
sudo virsh shutdown haos
```

Open a serial console when the domain explicitly configures one:

```bash
sudo virsh console <name>
```

Press `Ctrl+]` to disconnect. Use Cockpit for a graphical console, including for
the current HAOS domain. There is no direct libvirt equivalent of `incus exec`;
use SSH, the guest console, or QEMU guest-agent commands where supported.

Check host-side reconciliation:

```bash
sudo systemctl status nixvirt.service
sudo journalctl -u nixvirt.service -n 100 --no-pager
sudo journalctl -u libvirtd.service -n 100 --no-pager
```

For HAOS-specific backup, update, and `ha` CLI instructions, see
[Home Assistant](homeassistant.md).

## Removing a VM

Shut down the guest and back up its disk and NVRAM first. Removing a domain from
NixVirt's managed `domains` list undefines it during reconciliation; it does not
wipe the volume. Review the managed pools separately, then remove volume files
or ZFS data only after a separate retention decision.

Disabling the entire NixVirt module does not make guest data reproducible or
replace a backup. Keep old hypervisor state until the replacement has passed
network, application, backup, and restart checks.

## Troubleshooting

### The guest boots but has no LAN address

Check the guest interface name and PCI address. A migrated NIC may have changed
from `enp5s0` to `enp1s0`, leaving the old NetworkManager profile unused.
Inspect the actual guest address with:

```bash
sudo virsh domifaddr <name> --source agent
sudo virsh dumpxml <name>
```

### The VM restarts during a rebuild

NixVirt detected a definition change. Compare the generated XML with the active
definition and enable verbose reconciliation temporarily:

```nix
virtualisation.libvirt.verbose = true;
```

QEMU emulator and OVMF store-path changes are common causes. Do not use
`restart = true` for routine deployments.

### The storage pool or volume is missing

Confirm that `/storage/libvirt` is mounted and that the pool is active:

```bash
findmnt /storage/libvirt
sudo virsh pool-list --all
sudo virsh vol-list --pool default
```

Create the ZFS dataset before deployment; Disko declarations alone do not create
it.

### UEFI does not boot

Check the OVMF loader, NVRAM template, and Secure Boot setting in
`virsh dumpxml`. Keep the NVRAM file writable by libvirt/QEMU and use a firmware
configuration supported by the guest. HAOS expects UEFI with Secure Boot
disabled.

### `cloud-hypervisor` is marked insecure

The host uses QEMU only. `virtualization.nix` overrides the unused `virtchd` service
path so enabling NixOS libvirtd does not pull in the unrelated, currently
insecure `cloud-hypervisor` package. Do not broadly allow insecure packages just
to bypass this.

### Cockpit does not show the VM

Connect to `qemu:///system`, check that the user belongs to `libvirtd`, and
confirm that the domain exists with `virsh list --all`. Cockpit port `9090` must
also be allowed on `br0`.

## Reuse and customization

Keep VM-specific CPU, memory, firmware, devices, and storage in `vm/<name>.nix`.
Keep daemon, Cockpit, user-group, and shared host settings in `virtualization.nix`.
Add a helper only when several VMs repeat the same infrastructure pattern; keep
hardware that affects guest identity visible in the VM's declaration.
