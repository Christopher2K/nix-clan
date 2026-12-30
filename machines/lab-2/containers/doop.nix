{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.doop;
  smtpAddress = network.services.smtp-relay.address;
  doopPkgs = inputs.nixpkgs-immich.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  doopPackage = doopPkgs.callPackage ../../../packages/doop.nix { };
  doopUid = 10005;
  doopGid = 10005;
  postgresUid = 71;
  postgresGid = 71;
  localAddress = service.address;
  hostName = service.hostName;
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "doop";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "data";
        uid = doopUid;
        gid = doopGid;
        mode = "0700";
      }
      {
        path = "postgresql";
        uid = postgresUid;
        gid = postgresGid;
        mode = "0700";
      }
    ];

    bindMounts = {
      "/var/lib/doop" = {
        hostPath = "/storage/containers/doop/data";
        isReadOnly = false;
      };
      "/var/lib/postgresql" = {
        hostPath = "/storage/containers/doop/postgresql";
        isReadOnly = false;
      };
      "/run/secrets/cloudflared-token" = {
        hostPath = config.clan.core.vars.generators.cloudflared-doop.files.cloudflared-token.path;
        isReadOnly = true;
      };
      "/run/secrets/doop-environment" = {
        hostPath = config.clan.core.vars.generators.doop-auth.files.environment.path;
        isReadOnly = true;
      };
    };

    config = {
      fonts.packages = with pkgs; [
        liberation_ttf
        dejavu_fonts
        noto-fonts-color-emoji
      ];

      users = {
        groups = {
          doop.gid = doopGid;
          postgres.gid = postgresGid;
        };
        users = {
          doop = {
            uid = doopUid;
            group = "doop";
            isSystemUser = true;
            home = "/var/lib/doop";
            createHome = false;
          };
          postgres = {
            uid = postgresUid;
            group = "postgres";
          };
        };
      };

      services = {
        postgresql = {
          enable = true;
          ensureDatabases = [ "doop" ];
          ensureUsers = [
            {
              name = "doop";
              ensureDBOwnership = true;
            }
          ];
        };
      };

      systemd = {
        tmpfiles.rules = [
          "L+ /var/lib/doop/dist - - - - ${doopPackage}/share/doop/dist"
        ];

        services = {
          doop = {
            description = "Doop design canvas";
            after = [ "postgresql.target" ];
            requires = [ "postgresql.target" ];
            wantedBy = [ "multi-user.target" ];

            environment = {
              AUTH_TRUSTED_PROXIES = "127.0.0.1";
              BETTER_AUTH_URL = "https://${hostName}";
              DATABASE_URL = "postgres://doop@localhost/doop?host=/run/postgresql";
              EMAIL_FROM = "Doop <hey@notifications.coollab.dev>";
              HOST = "127.0.0.1";
              PORT = "4400";
              SMTP_HOST = smtpAddress;
              SMTP_PORT = "25";
              SMTP_SECURE = "false";
            };

            serviceConfig = {
              Type = "simple";
              User = "doop";
              Group = "doop";
              WorkingDirectory = "/var/lib/doop";
              EnvironmentFile = "/run/secrets/doop-environment";
              ExecStart = "${doopPackage}/bin/doop";
              Restart = "on-failure";
              RestartSec = "5s";
              TimeoutStopSec = "25s";
              UMask = "0077";
            };
          };

          postgresql.serviceConfig.StateDirectoryMode = lib.mkForce "0700";

          cloudflared-tunnel-coollab-doop = {
            description = "Cloudflare Tunnel for Doop";
            after = [
              "network-online.target"
              "doop.service"
            ];
            wants = [
              "network-online.target"
              "doop.service"
            ];
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              DynamicUser = true;
              LoadCredential = "cloudflared-token:/run/secrets/cloudflared-token";
              ExecStart = pkgs.writeShellScript "cloudflared-doop" ''
                exec ${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate run \
                  --token "$(${pkgs.coreutils}/bin/cat "$CREDENTIALS_DIRECTORY/cloudflared-token")"
              '';
              Restart = "on-failure";
              RestartSec = "5s";
            };
          };
        };
      };
    };
  })

  {
    users = {
      groups = {
        doop.gid = doopGid;
        postgres.gid = postgresGid;
      };

      users = {
        doop = {
          uid = doopUid;
          group = "doop";
          isSystemUser = true;
          home = "/var/lib/doop";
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
      doop-auth = {
        files.environment = {
          secret = true;
          owner = "doop";
          group = "doop";
          mode = "0400";
        };

        runtimeInputs = [ pkgs.openssl ];

        script = ''
          auth_secret="$(openssl rand -hex 32)"
          encryption_key="$(openssl rand -base64 32)"
          printf 'BETTER_AUTH_SECRET=%s\nSECRETS_ENCRYPTION_KEYS=k1:%s\n' \
            "$auth_secret" "$encryption_key" > "$out/environment"
        '';
      };

      cloudflared-doop = {
        files.cloudflared-token = {
          secret = true;
          mode = "0400";
        };

        prompts.cloudflared-token = {
          description = "Cloudflare dashboard connector token for ${hostName}";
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
