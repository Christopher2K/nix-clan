{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.transmission;
  localAddress = service.address;
  transmissionUid = 10008;
  jellyfinGid = 10007;
  webPort = 9091;
  peerPort = 51413;
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "transmission";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "data";
        uid = transmissionUid;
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
      "/var/lib/transmission" = {
        hostPath = "/storage/containers/transmission/data";
        isReadOnly = false;
      };
      "/media" = {
        hostPath = "/storage/media";
        isReadOnly = false;
      };
      "/var/lib/tailscale" = {
        hostPath = "/storage/containers/transmission/tailscale";
        isReadOnly = false;
      };
      "/run/secrets/transmission-rpc-auth" = {
        hostPath = config.clan.core.vars.generators.transmission-rpc.files.rpcAuth.path;
        isReadOnly = true;
      };
    };

    config = {
      networking.firewall.interfaces.eth0.allowedTCPPorts = [
        webPort
        peerPort
      ];
      networking.firewall.interfaces.eth0.allowedUDPPorts = [ peerPort ];

      users = {
        groups.jellyfin.gid = jellyfinGid;
        users.transmission = {
          uid = lib.mkForce transmissionUid;
          group = "jellyfin";
          isSystemUser = true;
        };
      };

      # Pre-create incomplete-dir so the unit's BindPaths has an existing source
      # without changing permissions on /media itself (shared with SMB/NFS).
      systemd.tmpfiles.rules = [
        "d /media/.incomplete 2770 ${toString transmissionUid} ${toString jellyfinGid} -"
      ];

      services.tailscale = {
        enable = true;
        interfaceName = "userspace-networking";
        disableTaildrop = true;
      };

      services.transmission = {
        enable = true;
        openPeerPorts = false;
        openRPCPort = false;
        downloadDirPermissions = null;
        user = "transmission";
        group = "jellyfin";
        credentialsFile = "/run/secrets/transmission-rpc-auth";

        settings = {
          download-dir = "/media";
          incomplete-dir-enabled = true;
          incomplete-dir = "/media/.incomplete";
          umask = "002";
          # Stop seeding once uploaded reaches 0.5x downloaded (can still be
          # overridden per torrent in the web UI). Transmission 4.1 persists
          # these settings.json keys as ratio-limit / ratio-limit-enabled
          # (RPC calls them seedRatioLimit / seedRatioLimited).
          "ratio-limit-enabled" = true;
          "ratio-limit" = 0.5;
          peer-port = peerPort;
          rpc-bind-address = "0.0.0.0";
          rpc-port = webPort;
          rpc-authentication-required = true;
          rpc-username = "christopher";
          # Password auth protects both LAN and tailnet access without IP
          # allowlists; allow .lan and tailnet hostnames through host checks.
          rpc-whitelist-enabled = false;
          rpc-host-whitelist-enabled = false;
        };
      };

      # Keep container UID/GID mappings 1:1 for /media and state bind mounts.
      # Disable the unit's RootDirectory chroot: inside nspawn, ProtectSystem=strict
      # plus RootDirectory breaks on /etc/os-release mount propagation (226/NAMESPACE).
      # The container itself provides isolation; ProtectSystem=full still keeps /usr
      # read-only while leaving /media writable.
      systemd.services.transmission.serviceConfig = {
        PrivateUsers = lib.mkForce false;
        RootDirectory = lib.mkForce "";
        BindPaths = lib.mkForce [ ];
        BindReadOnlyPaths = lib.mkForce [ ];
        ProtectSystem = lib.mkForce "full";
      };

      systemd.services.tailscale-serve-transmission = {
        description = "Tailscale Serve for Transmission";
        after = [
          "tailscaled.service"
          "transmission.service"
        ];
        wants = [
          "tailscaled.service"
          "transmission.service"
        ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "simple";
          Restart = "on-failure";
          RestartSec = "10s";
          ExecStart = pkgs.writeShellScript "tailscale-serve-transmission" ''
            for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
              if ${pkgs.tailscale}/bin/tailscale status --json 2>/dev/null \
                | ${pkgs.jq}/bin/jq -e '.BackendState == "Running"' >/dev/null; then
                exec ${pkgs.tailscale}/bin/tailscale serve \
                  --bg --yes --https=443 http://127.0.0.1:9091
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
    clan.core.vars.generators.transmission-rpc = {
      files.rpcAuth = {
        secret = true;
        mode = "0400";
      };

      runtimeInputs = [
        pkgs.openssl
        pkgs.jq
      ];
      script = ''
        pw="$(openssl rand -hex 24)"
        jq -n --arg pw "$pw" '{"rpc-password": $pw}' > "$out/rpcAuth"
      '';
    };
  }
]
