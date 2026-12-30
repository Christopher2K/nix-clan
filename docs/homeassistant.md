# Home Assistant on `lab-2`

Home Assistant OS 18.4 with Home Assistant Core 2026.12.3 runs as the Incus
virtual machine named `haos` on `lab-2`.

The Incus VM uses 2 CPUs, 4 GB RAM, a 64 GB root volume in the `default` ZFS
storage pool, UEFI with Secure Boot disabled, and the `br0` bridge. Its network
address is `192.168.1.100`, with MAC address `02:FA:57:AB:E9:82`. Home Assistant
Core listens on HTTP port `80`:

```text
http://192.168.1.100/
```

The Cloudflared add-on is enabled and running. NetworkManager uses `enp5s0`
without a PCI-path restriction, allowing DHCP to assign the address.

## Backups

Use Home Assistant's built-in backup feature before updates and keep an
encrypted off-host copy. The built-in backup includes Core configuration and
selected add-ons. An Incus or ZFS snapshot is not an independent backup.

List available backups with:

```bash
incus exec haos -- ha backups list
```

For a full cold Incus export, stop the instance first to ensure a consistent
image:

```bash
install -d -m 0700 /storage/backups
incus stop haos
incus export haos /storage/backups/haos-$(date +%Y%m%d-%H%M%S).tar.gz
incus start haos
```

Restore a known-good backup while the VM is stopped. Only one Home Assistant
instance may use this network identity at a time.

## Updates

Create a fresh Home Assistant backup, then review and apply updates through
**Settings → Updates** in the Home Assistant UI. Update add-ons, Home Assistant
Core, and Home Assistant OS separately, checking their release notes first.

Core and OS can also be updated from the host:

```bash
incus exec haos -- ha core update
incus exec haos -- ha os update
```

After an update, verify the dashboard, add-ons, integrations, devices,
automations, and recent logs. Check the installed versions with:

```bash
incus exec haos -- ha info
incus exec haos -- ha core info
incus exec haos -- ha os info
```

## Operations

Check the VM and its network:

```bash
incus list haos
incus exec haos -- ip -brief address show enp5s0
curl --fail http://192.168.1.100/
```

Check Home Assistant and add-ons:

```bash
incus exec haos -- ha info
incus exec haos -- ha core info
incus exec haos -- ha apps
```

Read the VM console and Home Assistant Core logs:

```bash
incus console --show-log haos
incus exec haos -- ha core logs
```
