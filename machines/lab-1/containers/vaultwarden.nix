{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.vaultwarden;
  smtpAddress = network.services.smtp-relay.address;
  localAddress = service.address;
  vaultwardenUid = 10004;
  vaultwardenGid = 10004;
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "vaultwarden";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "data";
        uid = vaultwardenUid;
        gid = vaultwardenGid;
        mode = "0700";
      }
      {
        path = "backups";
        uid = vaultwardenUid;
        gid = vaultwardenGid;
        mode = "0770";
      }
      {
        path = "tailscale";
        uid = 0;
        gid = 0;
        mode = "0700";
      }
    ];

    bindMounts = {
      "/var/lib/vaultwarden" = {
        hostPath = "/storage/containers/vaultwarden/data";
        isReadOnly = false;
      };
      "/var/backup/vaultwarden" = {
        hostPath = "/storage/containers/vaultwarden/backups";
        isReadOnly = false;
      };
      "/var/lib/tailscale" = {
        hostPath = "/storage/containers/vaultwarden/tailscale";
        isReadOnly = false;
      };
      "/run/secrets/vaultwarden-environment" = {
        hostPath = config.clan.core.vars.generators.vaultwarden-admin.files.environment.path;
        isReadOnly = true;
      };
    };

    config = {
      environment.systemPackages = [ pkgs.sqlite ];

      systemd.services = {
        backup-vaultwarden.unitConfig.ConditionPathExists = "/var/lib/vaultwarden/db.sqlite3";

        tailscale-serve-vaultwarden = {
          description = "Tailscale Serve for Vaultwarden";
          after = [
            "tailscaled.service"
            "vaultwarden.service"
          ];
          wants = [
            "tailscaled.service"
            "vaultwarden.service"
          ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "simple";
            Restart = "on-failure";
            RestartSec = "10s";
            ExecStart = pkgs.writeShellScript "tailscale-serve-vaultwarden" ''
              for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
                if ${pkgs.tailscale}/bin/tailscale status --json 2>/dev/null \
                  | ${pkgs.jq}/bin/jq -e '.BackendState == "Running"' >/dev/null; then
                  exec ${pkgs.tailscale}/bin/tailscale serve \
                    --bg --yes --https=443 http://127.0.0.1:8222
                fi
                ${pkgs.coreutils}/bin/sleep 2
              done
              echo "tailscaled did not reach Running state within 120s" >&2
              exit 1
            '';
          };
        };
      };

      users = {
        groups.vaultwarden.gid = vaultwardenGid;
        users.vaultwarden = {
          uid = vaultwardenUid;
          group = "vaultwarden";
        };
      };

      services.tailscale = {
        enable = true;
        interfaceName = "userspace-networking";
        disableTaildrop = true;
      };

      services.vaultwarden = {
        enable = true;
        dbBackend = "sqlite";
        backupDir = "/var/backup/vaultwarden";
        domain = service.hostName;
        environmentFile = "/run/secrets/vaultwarden-environment";

        config = {
          ROCKET_ADDRESS = "127.0.0.1";
          ROCKET_PORT = 8222;
          SIGNUPS_ALLOWED = false;
          INVITATIONS_ALLOWED = true;

          SMTP_HOST = smtpAddress;
          SMTP_PORT = 25;
          SMTP_SECURITY = "off";
          SMTP_FROM = "hey@notifications.coollab.dev";
          SMTP_FROM_NAME = "Vaultwarden";
        };
      };
    };
  })

  {
    users = {
      groups.vaultwarden.gid = vaultwardenGid;
      users.vaultwarden = {
        uid = vaultwardenUid;
        group = "vaultwarden";
        isSystemUser = true;
        home = "/var/lib/vaultwarden";
        createHome = false;
      };
    };

    clan.core.vars.generators.vaultwarden-admin = {
      files = {
        environment = {
          secret = true;
          mode = "0400";
        };
        token = {
          secret = true;
          mode = "0400";
        };
      };

      runtimeInputs = [
        pkgs.libargon2
        pkgs.openssl
      ];

      script = ''
        token="$(openssl rand -hex 32)"
        salt="$(openssl rand -base64 32)"
        hash="$(printf '%s' "$token" | argon2 "$salt" -e -id -k 65540 -t 3 -p 4)"

        printf '%s\n' "$token" > "$out/token"
        printf 'ADMIN_TOKEN=%s\n' "$hash" > "$out/environment"
      '';
    };
  }
]
