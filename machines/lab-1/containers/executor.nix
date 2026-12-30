{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.executor;
  localAddress = service.address;
  hostName = service.hostName;
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "executor";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "data";
        uid = 0;
        gid = 0;
        mode = "0700";
      }
    ];

    bindMounts = {
      "/var/lib/executor" = {
        hostPath = "/storage/containers/executor/data";
        isReadOnly = false;
      };
      "/run/secrets/cloudflared-token" = {
        hostPath = config.clan.core.vars.generators.cloudflared-executor.files.cloudflared-token.path;
        isReadOnly = true;
      };
    };

    config = {
      virtualisation.oci-containers = {
        backend = "podman";
        containers.executor = {
          image = "ghcr.io/usefulsoftwareco/executor-selfhost:2.0.0-beta.79";
          autoStart = true;

          environment = {
            BETTER_AUTH_URL = "https://${hostName}";
            EXECUTOR_DATA_DIR = "/app/data";
            EXECUTOR_ENVIRONMENT = "self-host";
            EXECUTOR_MOTEL_DATA_DIR = "/app/motel-data";
            EXECUTOR_TRUSTED_PROXIES = "127.0.0.1";
            HOST = "0.0.0.0";
            PORT = "4400";
          };

          ports = [ "127.0.0.1:4400:4400" ];
          volumes = [ "/var/lib/executor:/app/data" ];
          extraOptions = [
            "--init"
            "--stop-timeout=40"
            "--cgroups=disabled"
          ];
        };
      };

      systemd.services = {
        podman-executor.serviceConfig.Restart = lib.mkForce "always";

        cloudflared-tunnel-coollab-executor = {
          description = "Cloudflare Tunnel for Executor";
          after = [
            "network-online.target"
            "podman-executor.service"
          ];
          wants = [
            "network-online.target"
            "podman-executor.service"
          ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            DynamicUser = true;
            LoadCredential = "cloudflared-token:/run/secrets/cloudflared-token";
            ExecStart = pkgs.writeShellScript "cloudflared-executor" ''
              exec ${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate run \
                --token "$(${pkgs.coreutils}/bin/cat "$CREDENTIALS_DIRECTORY/cloudflared-token")"
            '';
            Restart = "on-failure";
            RestartSec = "5s";
          };
        };
      };
    };
  })

  {
    clan.core.vars.generators.cloudflared-executor = {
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
