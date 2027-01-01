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
  service = network.services.readarr;
  localAddress = service.address;
  webPort = 8787;
  # Match existing /media ownership (christopher:jellyfin), like Radarr/Sonarr.
  mediaUid = 1000;
  jellyfinGid = 10007;
  # Both nixpkgs inputs currently ship Readarr 0.4.18.2805; pin the
  # package (only) from nixpkgs-immich to match the other *arr apps.
  readarrPkgs = inputs.nixpkgs-immich.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
containerLib.mkBridgeContainer {
  name = "readarr";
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
    "/var/lib/readarr" = {
      hostPath = "/storage/containers/readarr/data";
      isReadOnly = false;
    };
    "/media" = {
      hostPath = "/storage/media";
      isReadOnly = false;
    };
    "/var/lib/tailscale" = {
      hostPath = "/storage/containers/readarr/tailscale";
      isReadOnly = false;
    };
  };

  config = {
    networking.firewall.interfaces.eth0.allowedTCPPorts = [ webPort ];

    users = {
      groups.jellyfin.gid = jellyfinGid;
      users.readarr = {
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

    services.readarr = {
      enable = true;
      package = readarrPkgs.readarr;
      openFirewall = false;
      user = "readarr";
      group = "jellyfin";
      settings.server = {
        port = webPort;
        bindaddress = "*";
      };
    };

    systemd.services.readarr.serviceConfig = {
      PrivateUsers = lib.mkForce false;
      UMask = lib.mkForce "0002";
    };

    systemd.services.tailscale-serve-readarr = {
      description = "Tailscale Serve for Readarr";
      after = [
        "tailscaled.service"
        "readarr.service"
      ];
      wants = [
        "tailscaled.service"
        "readarr.service"
      ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "simple";
        Restart = "on-failure";
        RestartSec = "10s";
        ExecStart = pkgs.writeShellScript "tailscale-serve-readarr" ''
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
