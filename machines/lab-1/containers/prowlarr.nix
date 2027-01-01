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
  service = network.services.prowlarr;
  # The clan-core 26.05 nixpkgs still ships Prowlarr 2.7.0.5723; pin the
  # package (only) from nixpkgs-immich, which already has 3.2.1.5871.
  prowlarrPkgs = inputs.nixpkgs-immich.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  localAddress = service.address;
  webPort = 9696;
  prowlarrUid = 10011;
in
containerLib.mkBridgeContainer {
  name = "prowlarr";
  localAddress = "${localAddress}/${toString network.lan.prefixLength}";
  machineHostName = service.machineHostName;
  stateVersion = config.system.stateVersion;

  storage.directories = [
    {
      path = "data";
      uid = prowlarrUid;
      gid = prowlarrUid;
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
    "/var/lib/prowlarr" = {
      hostPath = "/storage/containers/prowlarr/data";
      isReadOnly = false;
    };
    "/var/lib/tailscale" = {
      hostPath = "/storage/containers/prowlarr/tailscale";
      isReadOnly = false;
    };
  };

  config = {
    networking.firewall.interfaces.eth0.allowedTCPPorts = [ webPort ];

    users = {
      groups.prowlarr.gid = prowlarrUid;
      users.prowlarr = {
        uid = prowlarrUid;
        group = "prowlarr";
        home = "/var/lib/prowlarr";
        isSystemUser = true;
      };
    };

    # Disable DynamicUser: its StateDirectory private-dir migration fails on a
    # bind-mounted /var/lib/prowlarr (EBUSY).
    systemd.services.prowlarr.serviceConfig = {
      DynamicUser = lib.mkForce false;
      User = "prowlarr";
      Group = "prowlarr";
    };

    services.tailscale = {
      enable = true;
      interfaceName = "userspace-networking";
      disableTaildrop = true;
    };

    services.prowlarr = {
      enable = true;
      package = prowlarrPkgs.prowlarr;
      openFirewall = false;
      settings = {
        server = {
          port = webPort;
          bindaddress = "*";
        };
      };
    };

    systemd.services.tailscale-serve-prowlarr = {
      description = "Tailscale Serve for Prowlarr";
      after = [
        "tailscaled.service"
        "prowlarr.service"
      ];
      wants = [
        "tailscaled.service"
        "prowlarr.service"
      ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "simple";
        Restart = "on-failure";
        RestartSec = "10s";
        ExecStart = pkgs.writeShellScript "tailscale-serve-prowlarr" ''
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
