{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.jellyfin;
  localAddress = service.address;
  jellyfinUid = 10007;
  jellyfinGid = 10007;
  renderGid = 303;
  renderDevice = "/dev/dri/renderD128";
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "jellyfin";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "data";
        uid = jellyfinUid;
        gid = jellyfinGid;
        mode = "0750";
      }
      {
        path = "cache";
        uid = jellyfinUid;
        gid = jellyfinGid;
        mode = "0750";
      }
      {
        path = "tailscale";
        uid = 0;
        gid = 0;
        mode = "0700";
      }
    ];

    bindMounts = {
      "/var/lib/jellyfin" = {
        hostPath = "/storage/containers/jellyfin/data";
        isReadOnly = false;
      };
      "/var/cache/jellyfin" = {
        hostPath = "/storage/containers/jellyfin/cache";
        isReadOnly = false;
      };
      "/media" = {
        hostPath = "/storage/media";
        isReadOnly = true;
      };
      "/var/lib/tailscale" = {
        hostPath = "/storage/containers/jellyfin/tailscale";
        isReadOnly = false;
      };
      "/dev/dri" = {
        hostPath = "/dev/dri";
        isReadOnly = false;
      };
    };

    config = {
      networking.firewall.interfaces.eth0.allowedTCPPorts = [ 8096 ];
      networking.firewall.interfaces.eth0.allowedUDPPorts = [ 7359 ];

      users = {
        groups = {
          jellyfin.gid = jellyfinGid;
          render.gid = renderGid;
        };
        users.jellyfin = {
          uid = jellyfinUid;
          group = "jellyfin";
          extraGroups = [ "render" ];
        };
      };

      services.tailscale = {
        enable = true;
        interfaceName = "userspace-networking";
        disableTaildrop = true;
      };

      services.jellyfin = {
        enable = true;
        openFirewall = false;
        dataDir = "/var/lib/jellyfin";
        cacheDir = "/var/cache/jellyfin";

        hardwareAcceleration = {
          enable = true;
          type = "vaapi";
          device = renderDevice;
        };

        forceEncodingConfig = true;

        transcoding = {
          enableHardwareEncoding = true;
          hardwareEncodingCodecs.hevc = true;
          hardwareDecodingCodecs = {
            h264 = true;
            hevc = true;
            hevc10bit = true;
            mpeg2 = true;
            vc1 = true;
            vp9 = true;
          };
        };
      };

      # Keep host/container UID and render GID mappings 1:1 so bind-mounted
      # state, /dev/dri, and NFS media have predictable ownership inside nspawn.
      systemd.services.jellyfin.serviceConfig.PrivateUsers = lib.mkForce false;

      systemd.services.tailscale-serve-jellyfin = {
        description = "Tailscale Serve for Jellyfin";
        after = [
          "tailscaled.service"
          "jellyfin.service"
        ];
        wants = [
          "tailscaled.service"
          "jellyfin.service"
        ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "simple";
          Restart = "on-failure";
          RestartSec = "10s";
          ExecStart = pkgs.writeShellScript "tailscale-serve-jellyfin" ''
            for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
              if ${pkgs.tailscale}/bin/tailscale status --json 2>/dev/null \
                | ${pkgs.jq}/bin/jq -e '.BackendState == "Running"' >/dev/null; then
                exec ${pkgs.tailscale}/bin/tailscale serve \
                  --bg --yes --https=443 http://127.0.0.1:8096
              fi
              ${pkgs.coreutils}/bin/sleep 2
            done
            echo "tailscaled did not reach Running state within 120s" >&2
            exit 1
          '';
        };
      };
    };
  })

  {
    containers.jellyfin.allowedDevices = [
      {
        node = renderDevice;
        modifier = "rw";
      }
    ];

    boot.supportedFilesystems = [ "nfs" ];

    users = {
      groups.jellyfin.gid = jellyfinGid;
      users.jellyfin = {
        uid = jellyfinUid;
        group = "jellyfin";
        isSystemUser = true;
        home = "/storage/containers/jellyfin/data";
        createHome = false;
      };
    };

    fileSystems."/storage/media" = {
      device = "${network.hosts.lab-1.address}:/storage/media";
      fsType = "nfs";
      options = [
        "ro"
        "async"
        "noatime"
      ];
    };

    systemd.services."container@jellyfin" = {
      after = [ "storage-media.mount" ];
      requires = [ "storage-media.mount" ];
    };
  }
]
