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
  service = network.services.seerr;
  localAddress = service.address;
  webPort = 5055;
  seerrUid = 10012;
  # The clan-core 26.05 nixpkgs still ships Seerr 3.2.0; pin the
  # package (only) from nixpkgs-immich, which already has 3.5.2.
  seerrPkgs = inputs.nixpkgs-immich.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
containerLib.mkBridgeContainer {
  name = "seerr";
  localAddress = "${localAddress}/${toString network.lan.prefixLength}";
  machineHostName = service.machineHostName;
  stateVersion = config.system.stateVersion;

  storage.directories = [
    {
      path = "data";
      uid = seerrUid;
      gid = seerrUid;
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
    "/var/lib/seerr" = {
      hostPath = "/storage/containers/seerr/data";
      isReadOnly = false;
    };
    "/var/lib/tailscale" = {
      hostPath = "/storage/containers/seerr/tailscale";
      isReadOnly = false;
    };
  };

  config = {
    networking.firewall.interfaces.eth0.allowedTCPPorts = [ webPort ];

    users = {
      groups.seerr.gid = seerrUid;
      users.seerr = {
        uid = seerrUid;
        group = "seerr";
        home = "/var/lib/seerr";
        isSystemUser = true;
      };
    };

    # Disable DynamicUser: its StateDirectory private-dir migration fails on a
    # bind-mounted /var/lib/seerr (EBUSY).
    systemd.services.seerr.serviceConfig = {
      DynamicUser = lib.mkForce false;
      User = "seerr";
      Group = "seerr";
    };

    services.tailscale = {
      enable = true;
      interfaceName = "userspace-networking";
      disableTaildrop = true;
    };

    services.seerr = {
      enable = true;
      package = seerrPkgs.seerr;
      openFirewall = false;
      port = webPort;
      configDir = "/var/lib/seerr/";
    };

    systemd.services.tailscale-serve-seerr = {
      description = "Tailscale Serve for Seerr";
      after = [
        "tailscaled.service"
        "seerr.service"
      ];
      wants = [
        "tailscaled.service"
        "seerr.service"
      ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "simple";
        Restart = "on-failure";
        RestartSec = "10s";
        ExecStart = pkgs.writeShellScript "tailscale-serve-seerr" ''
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
