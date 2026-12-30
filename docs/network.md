# Network inventory

[`modules/network.nix`](../modules/network.nix) is the authoritative inventory for static LAN
addresses, service hostnames, the gateway, and DNS servers. Nix configuration
must reference this file instead of repeating addresses in machine or service
modules.

## Layout

- `lan` contains the network address, prefix length, gateway, and nameservers.
- `hosts` contains physical or virtual machines.
- `services` contains one entry per service, with its address, host machine,
  machine hostname, and public service hostname where applicable.

`machineHostName` is the machine's LAN identity. For example, Doop uses `doop`,
which Proxmox can publish as `doop.lan`. The separate `hostName` field is the
application's public hostname, such as `doop.coollab.dev`. VM entries also
include their stable `macAddress` for DHCP reservations. NixVirt cannot set the
hostname inside the guest OS or create the external DHCP reservation.

Addresses in the inventory do not include a CIDR suffix. Append
`network.lan.prefixLength` when a NixOS option requires one.

## Address allocation

Keep existing addresses stable unless a deliberate renumbering is planned. Use
`192.168.1.100` through `192.168.1.199` for static service containers and VMs.
HAOS remains at `.100` and OmniRoute at `.101`; allocate subsequent services
consecutively from `.102`. Host and infrastructure addresses remain outside
that range.

Before assigning an address:

1. Check `modules/network.nix` for existing allocations.
2. Confirm that the address is outside the router's DHCP allocation range or
   covered by an appropriate reservation.
3. Check the router and live LAN for devices not managed by this repository.
4. Add the service entry to `modules/network.nix` and reference it from the service
   module.

The host configuration checks for duplicate addresses across the host and
service inventories during Nix evaluation. This does not detect devices outside
the repository.

## Example

```nix
let
  network = import ../../../modules/network.nix;
  service = network.services.example;
in
containerLib.mkBridgeContainer {
  name = "example";
  localAddress = "${service.address}/${toString network.lan.prefixLength}";
  machineHostName = service.machineHostName;
  # ...
}
```

After changing the inventory, run `nix flake check --no-build` before deploying.
