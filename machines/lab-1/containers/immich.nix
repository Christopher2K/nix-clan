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
  service = network.services.immich;
  immichPkgs = inputs.nixpkgs-immich.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  immichUid = 10002;
  immichGid = 10002;
  postgresUid = 71;
  postgresGid = 71;
  hostName = service.hostName;
  localAddress = service.address;
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "immich";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "library";
        uid = immichUid;
        gid = immichGid;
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
      "/var/lib/immich" = {
        hostPath = "/storage/containers/immich/library";
        isReadOnly = false;
      };
      "/var/lib/postgresql" = {
        hostPath = "/storage/containers/immich/postgresql";
        isReadOnly = false;
      };
      "/run/secrets/cloudflared-token" = {
        hostPath = config.clan.core.vars.generators.cloudflared-immich.files.cloudflared-token.path;
        isReadOnly = true;
      };
    };

    config = {
      disabledModules = [ "services/web-apps/immich.nix" ];
      imports = [
        "${inputs.nixpkgs-immich}/nixos/modules/services/web-apps/immich.nix"
      ];

      users = {
        groups = {
          immich.gid = immichGid;
          postgres.gid = postgresGid;
        };
        users = {
          immich = {
            uid = immichUid;
            group = "immich";
          };
          postgres = {
            uid = postgresUid;
            group = "postgres";
          };
        };
      };

      services.immich = {
        enable = true;
        package = immichPkgs.immich;
        host = "";
        port = 2283;
        openFirewall = true;
        mediaLocation = "/var/lib/immich";
        machine-learning.environment.HOME = "/var/cache/immich";
      };

      systemd.services = {
        immich-server.serviceConfig.StateDirectoryMode = "0700";
        postgresql.serviceConfig.StateDirectoryMode = lib.mkForce "0700";

        cloudflared-tunnel-coollab-immich = {
          description = "Cloudflare Tunnel for Immich";
          after = [
            "network-online.target"
            "immich-server.service"
          ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            DynamicUser = true;
            LoadCredential = "cloudflared-token:/run/secrets/cloudflared-token";
            ExecStart = pkgs.writeShellScript "cloudflared-immich" ''
              export TUNNEL_TOKEN="$(${pkgs.coreutils}/bin/cat "$CREDENTIALS_DIRECTORY/cloudflared-token")"
              exec ${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate run
            '';
            Restart = "on-failure";
            RestartSec = "5s";
          };
        };
      };
    };
  })

  {
    users = {
      groups = {
        immich.gid = immichGid;
        postgres.gid = postgresGid;
      };

      users = {
        immich = {
          uid = immichUid;
          group = "immich";
          isSystemUser = true;
          home = "/var/lib/immich";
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

    clan.core.vars.generators.cloudflared-immich = {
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
  }
]
