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
  service = network.services.sonarr;
  # The clan-core 26.05 nixpkgs still ships Sonarr 4.0.20.3014; pin the
  # package (only) from nixpkgs-immich, which already has 5.0.0.2997.
  sonarrPkgs = inputs.nixpkgs-immich.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  localAddress = service.address;
  webPort = 8989;
  # Match existing /media/shows and /media/anime ownership (christopher:jellyfin).
  mediaUid = 1000;
  jellyfinGid = 10007;
in
containerLib.mkBridgeContainer {
  name = "sonarr";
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
    "/var/lib/sonarr" = {
      hostPath = "/storage/containers/sonarr/data";
      isReadOnly = false;
    };
    "/media" = {
      hostPath = "/storage/media";
      isReadOnly = false;
    };
    "/var/lib/tailscale" = {
      hostPath = "/storage/containers/sonarr/tailscale";
      isReadOnly = false;
    };
  };

  config = {
    networking.firewall.interfaces.eth0.allowedTCPPorts = [ webPort ];

    users = {
      groups.jellyfin.gid = jellyfinGid;
      users.sonarr = {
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

    services.sonarr = {
      enable = true;
      package = sonarrPkgs.sonarr;
      openFirewall = false;
      user = "sonarr";
      group = "jellyfin";
      settings = {
        server = {
          port = webPort;
          bindaddress = "*";
        };
      };
    };

    systemd.services.sonarr.serviceConfig = {
      PrivateUsers = lib.mkForce false;
      UMask = lib.mkForce "0002";
    };

    systemd.services.tailscale-serve-sonarr = {
      description = "Tailscale Serve for Sonarr";
      after = [
        "tailscaled.service"
        "sonarr.service"
      ];
      wants = [
        "tailscaled.service"
        "sonarr.service"
      ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "simple";
        Restart = "on-failure";
        RestartSec = "10s";
        ExecStart = pkgs.writeShellScript "tailscale-serve-sonarr" ''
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
