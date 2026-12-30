{
  inputs,
  lib,
  pkgs,
  ...
}:

let
  network = import ../../../modules/network.nix;
  service = network.services.haos;
  nixvirt = inputs.NixVirt;
  haos =
    lib.recursiveUpdate
      (nixvirt.lib.domain.templates.linux {
        name = service.machineHostName;
        uuid = "7e410cd1-03f4-4a67-bd82-f6297e3f3405";
        vcpu.count = 2;
        memory = {
          count = 4;
          unit = "GiB";
        };
        storage_vol = {
          pool = "default";
          volume = "haos.qcow2";
        };
        bridge_name = "br0";
        net_iface_mac = service.macAddress;
        virtio_video = false;
      })
      {
        os = {
          loader = {
            readonly = true;
            secure = false;
            type = "pflash";
            path = "${pkgs.OVMF.fd}/FV/OVMF_CODE.fd";
          };
          nvram = {
            template = "${pkgs.OVMF.fd}/FV/OVMF_VARS.fd";
            path = "/storage/libvirt/haos.nvram";
          };
          boot = [ { dev = "hd"; } ];
        };
        devices = {
          # Cockpit's embedded console supports VNC, not SPICE.
          graphics = {
            type = "vnc";
            autoport = true;
            listen = {
              type = "address";
              address = "127.0.0.1";
            };
            image = null;
            gl = null;
          };
          audio = null;
          sound = null;
          channel = [
            {
              type = "unix";
              target = {
                type = "virtio";
                name = "org.qemu.guest_agent.0";
              };
            }
          ];
          redirdev = [ ];

          # Keep the NIC at the same PCI address used by Incus so HAOS retains enp5s0.
          interface.address = {
            type = "pci";
            domain = 0;
            bus = 5;
            slot = 0;
            function = 0;
          };
          memballoon = {
            model = "virtio";
            address = {
              type = "pci";
              domain = 0;
              bus = 7;
              slot = 0;
              function = 0;
            };
          };
        };
        on_reboot = "restart";
      };
in
{
  virtualisation.libvirt.connections."qemu:///system" = {
    pools = [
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
              name = "haos.qcow2";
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
    domains = [
      {
        definition = nixvirt.lib.domain.writeXML haos;
        active = true;
      }
    ];
  };
}
