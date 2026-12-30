{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.nextcloud;
  nextcloudUid = 10001;
  nextcloudGid = 10001;
  postgresUid = 71;
  postgresGid = 71;
  localAddress = service.address;
  hostName = service.hostName;
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "nextcloud";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "home";
        uid = nextcloudUid;
        gid = nextcloudGid;
      }
      {
        path = "postgresql";
        uid = postgresUid;
        gid = postgresGid;
        mode = "0700";
      }
    ];

    bindMounts = {
      "/var/lib/nextcloud" = {
        hostPath = "/storage/containers/nextcloud/home";
        isReadOnly = false;
      };
      "/var/lib/postgresql" = {
        hostPath = "/storage/containers/nextcloud/postgresql";
        isReadOnly = false;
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

    config = {
      networking.firewall.interfaces.eth0.allowedTCPPorts = [ 80 ];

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
            addr = localAddress;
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
    };
  })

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
  }
]
