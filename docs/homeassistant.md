# Home Assistant on `lab-2`

Home Assistant OS 18.4 with Home Assistant Core 2026.12.4 runs as the libvirt/QEMU
virtual machine named `haos` on `lab-2`. NixVirt declares the domain, its storage
pool, and its volume in `machines/lab-2/vm/haos.nix`.

The VM uses 2 CPUs, 4 GB RAM, a 64 GB QCOW2 root volume on `storage/libvirt`,
UEFI with Secure Boot disabled, and the `br0` bridge. Its network identity is
recorded in `modules/network.nix`: machine hostname `haos`, address
`192.168.1.100`, and MAC address `02:FA:57:AB:E9:82`. Home Assistant Core
listens on HTTP port `80`:

```text
http://192.168.1.100/
```

Cockpit provides the browser interface for the VM and its console:

```text
https://192.168.1.13:9090/
```

The Cloudflared add-on is enabled and running. NetworkManager uses `enp5s0`
without a PCI-path restriction, allowing DHCP to assign the address.

## Backups

Use Home Assistant's built-in backup feature before updates and keep an
encrypted off-host copy. The built-in backup includes Core configuration and
selected add-ons. A QCOW2 or ZFS snapshot is not an independent backup.

For a full cold disk backup, stop the domain first to ensure a consistent image:

```bash
install -d -m 0700 /storage/backups
virsh shutdown haos
while [ "$(virsh domstate haos)" != "shut off" ]; do sleep 2; done
backup=/storage/backups/haos-$(date +%Y%m%d-%H%M%S)
qemu-img convert -p -O qcow2 /storage/libvirt/haos.qcow2 "$backup.qcow2"
cp --preserve=mode,timestamps /storage/libvirt/haos.nvram "$backup.nvram"
virsh start haos
```

Copy the disk and NVRAM backups off-host. Restore a known-good backup only while
the VM is stopped. Only one Home Assistant instance may use this network identity
at a time.

## Updates

Create a fresh Home Assistant backup, then review and apply updates through
**Settings → Updates** in the Home Assistant UI. Update add-ons, Home Assistant
Core, and Home Assistant OS separately, checking their release notes first.

To use the `ha` command, open the HAOS graphical console through Cockpit's
**Machines** page.

After an update, verify the dashboard, add-ons, integrations, devices,
automations, and recent logs. Check the installed versions with `ha info`,
`ha core info`, and `ha os info` at the HAOS console.

## Operations

Check the VM and its network:

```bash
virsh domstate haos
virsh domifaddr haos --source agent
curl --fail http://192.168.1.100/
```

Check Home Assistant and its add-ons at the HAOS console:

```bash
ha info
ha apps
```

Read the VM console through Cockpit and run this at the HAOS console for Home
Assistant Core logs:

```bash
ha core logs
```
