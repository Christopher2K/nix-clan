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
  service = network.services.sabnzbd;
  localAddress = service.address;
  webPort = 8080;
  # Match existing /media ownership (christopher:jellyfin), like Radarr/Sonarr.
  mediaUid = 1000;
  jellyfinGid = 10007;
  # The clan-core 26.05 nixpkgs still ships SABnzbd 5.1.2; pin the
  # package (only) from nixpkgs-immich, which already has 5.2.0.
  # SABnzbd depends on the unfree unrar package in that set.
  sabnzbdPkgs = import inputs.nixpkgs-immich {
    inherit (pkgs) system;
    config.allowUnfree = true;
  };
in
containerLib.mkBridgeContainer {
  name = "sabnzbd";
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
    "/var/lib/sabnzbd" = {
      hostPath = "/storage/containers/sabnzbd/data";
      isReadOnly = false;
    };
    "/media" = {
      hostPath = "/storage/media";
      isReadOnly = false;
    };
    "/var/lib/tailscale" = {
      hostPath = "/storage/containers/sabnzbd/tailscale";
      isReadOnly = false;
    };
  };

  config = {
    networking.firewall.interfaces.eth0.allowedTCPPorts = [ webPort ];

    users = {
      groups.jellyfin.gid = jellyfinGid;
      users.sabnzbd = {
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

    services.sabnzbd = {
      enable = true;
      package = sabnzbdPkgs.sabnzbd;
      openFirewall = false;
      user = "sabnzbd";
      group = "jellyfin";
      # Let the web UI change settings (categories, servers) and persist them.
      allowConfigWrite = true;
      settings.misc = {
        host = "0.0.0.0";
        port = webPort;
        inet_exposure = 5;
        # Unpackers can ignore UMask; force 0775 folders / 0664 files.
        permissions = "0775";
        host_whitelist = "sabnzbd.toyger-bass.ts.net, sabnzbd.lan, sabnzbd.coollab.dev, 192.168.1.118, 100.122.173.47";
      };
    };

    systemd.services.sabnzbd.serviceConfig = {
      PrivateUsers = lib.mkForce false;
      UMask = lib.mkForce "0002";
    };

    systemd.services.tailscale-serve-sabnzbd = {
      description = "Tailscale Serve for SABnzbd";
      after = [
        "tailscaled.service"
        "sabnzbd.service"
      ];
      wants = [
        "tailscaled.service"
        "sabnzbd.service"
      ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "simple";
        Restart = "on-failure";
        RestartSec = "10s";
        ExecStart = pkgs.writeShellScript "tailscale-serve-sabnzbd" ''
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
