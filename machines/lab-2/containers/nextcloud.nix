{ config, pkgs, ... }:

let
  nextcloudUid = 10001;
  nextcloudGid = 10001;
  postgresUid = 71;
  postgresGid = 71;
  hostName = "cloud.coollab.dev";
in
{
  users = {
    groups = {
      nextcloud.gid = nextcloudGid;
      postgres.gid = postgresGid;
    };

    users = {
      nextcloud = {
        uid = nextcloudUid;
        group = "nextcloud";
        isSystemUser = true;
        home = "/var/lib/nextcloud";
        createHome = false;
      };
      postgres = {
        uid = postgresUid;
        group = "postgres";
        isSystemUser = true;
        home = "/var/lib/postgresql";
        createHome = false;
      };
    };
  };

  systemd = {
    tmpfiles.rules = [
      "d /storage/containers 0750 root root -"
      "d /storage/containers/nextcloud 0750 root root -"
      "d /storage/containers/nextcloud/home 0750 ${toString nextcloudUid} ${toString nextcloudGid} -"
      "d /storage/containers/nextcloud/postgresql 0700 ${toString postgresUid} ${toString postgresGid} -"
    ];

    services."container@nextcloud" = {
      after = [
        "storage-documents.mount"
        "storage-containers.mount"
      ];
      requires = [
        "storage-documents.mount"
        "storage-containers.mount"
      ];
    };
  };

  clan.core.vars.generators = {
    nextcloud-admin = {
      files.admin-password = {
        secret = true;
        mode = "0400";
      };

      runtimeInputs = [ pkgs.openssl ];
      script = "openssl rand -hex 32 > \"$out/admin-password\"";
    };

    cloudflared-nextcloud = {
      files.cloudflared-token = {
        secret = true;
        mode = "0400";
      };

      prompts.cloudflared-token = {
        description = "Cloudflare dashboard connector token";
        type = "hidden";
        persist = true;
      };

      runtimeInputs = [ pkgs.coreutils ];

      script = ''
        cat "$prompts/cloudflared-token" > "$out/cloudflared-token"
      '';
    };
  };

  containers.nextcloud = {
    autoStart = true;
    privateNetwork = true;
    privateUsers = "no";
    hostBridge = "br0";
    localAddress = "192.168.1.110/24";

    bindMounts = {
      "/var/lib/nextcloud" = {
        hostPath = "/storage/containers/nextcloud/home";
        isReadOnly = false;
      };
      "/var/lib/postgresql" = {
        hostPath = "/storage/containers/nextcloud/postgresql";
        isReadOnly = false;
      };
      "/srv/documents" = {
        hostPath = "/storage/documents";
        isReadOnly = true;
      };
      "/run/secrets/nextcloud-admin-password" = {
        hostPath = config.clan.core.vars.generators.nextcloud-admin.files.admin-password.path;
        isReadOnly = true;
      };
      "/run/secrets/cloudflared-token" = {
        hostPath = config.clan.core.vars.generators.cloudflared-nextcloud.files.cloudflared-token.path;
        isReadOnly = true;
      };
    };

    config = { ... }: {
      networking = {
        hostName = "nextcloud";
        useDHCP = false;
        useHostResolvConf = false;
        defaultGateway = {
          address = "192.168.1.1";
          interface = "eth0";
        };
        nameservers = [ "192.168.1.1" ];
        firewall = {
          enable = true;
          interfaces.eth0.allowedTCPPorts = [ 80 ];
        };
      };

      users = {
        groups = {
          nextcloud.gid = nextcloudGid;
          postgres.gid = postgresGid;
        };
        users = {
          nextcloud = {
            uid = nextcloudUid;
            group = "nextcloud";
          };
          postgres = {
            uid = postgresUid;
            group = "postgres";
          };
        };
      };

      services = {
        resolved.enable = true;

        nextcloud = {
          enable = true;
          package = pkgs.nextcloud35;
          hostName = hostName;
          home = "/var/lib/nextcloud";
          datadir = "/var/lib/nextcloud";
          https = true;
          appstoreEnable = false;
          configureRedis = true;

          database.createLocally = true;
          config = {
            dbtype = "pgsql";
            adminuser = "admin";
            adminpassFile = "/run/secrets/nextcloud-admin-password";
          };

          settings = {
            overwritehost = hostName;
            overwriteprotocol = "https";
            "overwrite.cli.url" = "https://${hostName}";
            trusted_proxies = [ "127.0.0.1" ];
          };
        };

        nginx.virtualHosts.${hostName}.listen = [
          {
            addr = "127.0.0.1";
            port = 80;
          }
          {
            addr = "192.168.1.110";
            port = 80;
          }
        ];

      };

      systemd.services.cloudflared-tunnel-coollab-nextcloud = {
        description = "Cloudflare Tunnel for Nextcloud";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          DynamicUser = true;
          LoadCredential = "cloudflared-token:/run/secrets/cloudflared-token";
          ExecStart = pkgs.writeShellScript "cloudflared-nextcloud" ''
            exec ${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate run \
              --token "$(${pkgs.coreutils}/bin/cat "$CREDENTIALS_DIRECTORY/cloudflared-token")"
          '';
          Restart = "on-failure";
          RestartSec = "5s";
        };
      };

      system.stateVersion = "26.05";
    };
  };
}
