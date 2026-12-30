{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.omniroute;
  omnirouteUid = 1000;
  omnirouteGid = 1000;
  localAddress = service.address;
  hostName = service.hostName;
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "omniroute";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "data";
        uid = omnirouteUid;
        gid = omnirouteGid;
        mode = "0700";
      }
    ];

    bindMounts = {
      "/var/lib/omniroute" = {
        hostPath = "/storage/containers/omniroute/data";
        isReadOnly = false;
      };
      "/run/secrets/cloudflared-token" = {
        hostPath = config.clan.core.vars.generators.cloudflared-omniroute.files.cloudflared-token.path;
        isReadOnly = true;
      };
    };

    config = {
      networking.firewall.allowedTCPPorts = [ 20128 ];

      virtualisation.oci-containers = {
        backend = "podman";
        containers.omniroute = {
          image = "docker.io/cheaperinference/omniroute:3.8.55";
          autoStart = true;

          environment = {
            AUTH_COOKIE_SECURE = "true";
            DATA_DIR = "/app/data";
            NEXT_PUBLIC_BASE_URL = "https://${hostName}";
            OMNIROUTE_MEMORY_MB = "8192";
          };

          ports = [ "20128:20128" ];
          volumes = [ "/var/lib/omniroute:/app/data" ];
          extraOptions = [
            "--cgroups=disabled"
            "--cap-drop=ALL"
            "--security-opt=no-new-privileges:true"
          ];
        };
      };

      systemd.services.cloudflared-tunnel-coollab-omniroute = {
        description = "Cloudflare Tunnel for OmniRoute";
        after = [
          "network-online.target"
          "podman-omniroute.service"
        ];
        wants = [
          "network-online.target"
          "podman-omniroute.service"
        ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          DynamicUser = true;
          LoadCredential = "cloudflared-token:/run/secrets/cloudflared-token";
          ExecStart = pkgs.writeShellScript "cloudflared-omniroute" ''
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
    clan.core.vars.generators.cloudflared-omniroute = {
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
