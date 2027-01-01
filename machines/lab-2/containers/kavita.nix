{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.kavita;
  localAddress = service.address;
  # Pinned ahead of the clan nixpkgs (nixos-26.05) 0.9.0.2; see docs/kavita.md.
  kavitaPackage = pkgs.callPackage ../../../packages/kavita/package.nix { };
  kavitaUid = 10006;
  kavitaGid = 10006;
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "kavita";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "tailscale";
        uid = 0;
        gid = 0;
        mode = "0700";
      }
    ];

    bindMounts = {
      "/var/lib/kavita" = {
        hostPath = "/storage/books/kavita/data";
        isReadOnly = false;
      };
      "/library" = {
        hostPath = "/storage/books/kavita/library";
        isReadOnly = false;
      };
      "/var/lib/tailscale" = {
        hostPath = "/storage/containers/kavita/tailscale";
        isReadOnly = false;
      };
      "/run/secrets/kavita-tokenKey" = {
        hostPath = config.clan.core.vars.generators.kavita-token.files.tokenKey.path;
        isReadOnly = true;
      };
    };

    config = {
      networking.firewall.interfaces.eth0.allowedTCPPorts = [ 5000 ];

      users = {
        groups.kavita.gid = kavitaGid;
        users.kavita = {
          uid = kavitaUid;
          group = "kavita";
        };
      };

      services.tailscale = {
        enable = true;
        interfaceName = "userspace-networking";
        disableTaildrop = true;
      };

      services.kavita = {
        enable = true;
        package = kavitaPackage;
        dataDir = "/var/lib/kavita";
        tokenKeyFile = "/run/secrets/kavita-tokenKey";
        settings = {
          Port = 5000;
          IpAddresses = "127.0.0.1,${localAddress}";
        };
      };

      systemd.services.tailscale-serve-kavita = {
        description = "Tailscale Serve for Kavita";
        after = [
          "tailscaled.service"
          "kavita.service"
        ];
        wants = [
          "tailscaled.service"
          "kavita.service"
        ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "simple";
          Restart = "on-failure";
          RestartSec = "10s";
          ExecStart = pkgs.writeShellScript "tailscale-serve-kavita" ''
            for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
              if ${pkgs.tailscale}/bin/tailscale status --json 2>/dev/null \
                | ${pkgs.jq}/bin/jq -e '.BackendState == "Running"' >/dev/null; then
                exec ${pkgs.tailscale}/bin/tailscale serve \
                  --bg --yes --https=443 http://127.0.0.1:5000
              fi
              ${pkgs.coreutils}/bin/sleep 2
            done
            echo "tailscaled did not reach Running state within 120s" >&2
            exit 1
          '';
        };
      };
    };
  })

  {
    boot.supportedFilesystems = [ "nfs" ];

    users = {
      groups.kavita.gid = kavitaGid;
      users.kavita = {
        uid = kavitaUid;
        group = "kavita";
        isSystemUser = true;
        home = "/storage/books/kavita/data";
        createHome = false;
      };
    };

    fileSystems."/storage/books" = {
      device = "${network.hosts.lab-1.address}:/storage/books";
      fsType = "nfs";
      options = [
        "rw"
        "async"
        "noatime"
      ];
    };

    systemd.services."container@kavita" = {
      after = [ "storage-books.mount" ];
      requires = [ "storage-books.mount" ];
    };

    clan.core.vars.generators.kavita-token = {
      files.tokenKey = {
        secret = true;
        mode = "0400";
      };

      runtimeInputs = [ pkgs.coreutils ];
      script = ''
        head -c 64 /dev/urandom | base64 --wrap=0 > "$out/tokenKey"
      '';
    };
  }
]
