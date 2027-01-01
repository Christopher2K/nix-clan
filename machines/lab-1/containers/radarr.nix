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
  service = network.services.radarr;
  # The clan-core 26.05 nixpkgs still ships Radarr 6.4.4.10685; pin the
  # package (only) from nixpkgs-immich, which already has 7.0.3.10918.
  radarrPkgs = inputs.nixpkgs-immich.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  localAddress = service.address;
  webPort = 7878;
  # Match existing /media/films ownership (christopher:jellyfin).
  mediaUid = 1000;
  jellyfinGid = 10007;
in
containerLib.mkBridgeContainer {
  name = "radarr";
  localAddress = "${localAddress}/${toString network.lan.prefixLength}";
  machineHostName = service.machineHostName;
  stateVersion = config.system.stateVersion;

  storage.directories = [
    {
      path = "data";
      uid = mediaUid;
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
    "/var/lib/radarr" = {
      hostPath = "/storage/containers/radarr/data";
      isReadOnly = false;
    };
    "/media" = {
      hostPath = "/storage/media";
      isReadOnly = false;
    };
    "/var/lib/tailscale" = {
      hostPath = "/storage/containers/radarr/tailscale";
      isReadOnly = false;
    };
  };

  config = {
    networking.firewall.interfaces.eth0.allowedTCPPorts = [ webPort ];

    users = {
      groups.jellyfin.gid = jellyfinGid;
      users.radarr = {
        uid = lib.mkForce mediaUid;
        group = "jellyfin";
        isSystemUser = true;
      };
    };

    services.tailscale = {
      enable = true;
      interfaceName = "userspace-networking";
      disableTaildrop = true;
    };

    services.radarr = {
      enable = true;
      package = radarrPkgs.radarr;
      openFirewall = false;
      user = "radarr";
      group = "jellyfin";
      settings = {
        server = {
          port = webPort;
          bindaddress = "*";
        };
      };
    };

    systemd.services.radarr.serviceConfig = {
      PrivateUsers = lib.mkForce false;
      UMask = lib.mkForce "0002";
      # Upstream tmpfiles can leave /var/lib/radarr/.config owned by root:root.
      ExecStartPre = [
        "+${pkgs.coreutils}/bin/install -d -m 0750 -o ${toString mediaUid} -g ${toString jellyfinGid} /var/lib/radarr /var/lib/radarr/.config"
        "+${pkgs.coreutils}/bin/install -d -m 0700 -o ${toString mediaUid} -g ${toString jellyfinGid} /var/lib/radarr/.config/Radarr"
      ];
    };

    systemd.services.tailscale-serve-radarr = {
      description = "Tailscale Serve for Radarr";
      after = [
        "tailscaled.service"
        "radarr.service"
      ];
      wants = [
        "tailscaled.service"
        "radarr.service"
      ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "simple";
        Restart = "on-failure";
        RestartSec = "10s";
        ExecStart = pkgs.writeShellScript "tailscale-serve-radarr" ''
          for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
            if ${pkgs.tailscale}/bin/tailscale status --json 2>/dev/null \
              | ${pkgs.jq}/bin/jq -e '.BackendState == "Running"' >/dev/null; then
              exec ${pkgs.tailscale}/bin/tailscale serve \
                --bg --yes --https=443 http://127.0.0.1:${toString webPort}
            fi
            ${pkgs.coreutils}/bin/sleep 2
          done
          echo "tailscaled did not reach Running state within 120s" >&2
          exit 1
        '';
      };
    };
  };
}
