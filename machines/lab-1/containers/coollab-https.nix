{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.coollab-https;
  localAddress = service.address;

  # Backends are the LAN addresses of the service containers; the
  # *.coollab.dev dnsmasq records point at this container's Tailscale IP.
  backends = [
    {
      name = "prowlarr";
      address = network.services.prowlarr.address;
      port = 9696;
    }
    {
      name = "sonarr";
      address = network.services.sonarr.address;
      port = 8989;
    }
    {
      name = "radarr";
      address = network.services.radarr.address;
      port = 7878;
    }
    {
      name = "sabnzbd";
      address = network.services.sabnzbd.address;
      port = 8080;
    }
    {
      name = "jellyfin";
      address = network.services.jellyfin.address;
      port = 8096;
    }
  ];
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "coollab-https";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    bindMounts = {
      "/run/secrets/cloudflare-api-token" = {
        hostPath = config.clan.core.vars.generators.cloudflare-api-token.files."cloudflare-api-token".path;
        isReadOnly = true;
      };
    };

    config = {
      networking.firewall.interfaces.eth0.allowedTCPPorts = [ 443 ];

      services.tailscale = {
        enable = true;
        interfaceName = "userspace-networking";
        disableTaildrop = true;
      };

      # One wildcard certificate for *.coollab.dev via the DNS-01
      # challenge, so no public web server is needed. Only the
      # _acme-challenge TXT record is touched; Cloudflare Tunnel
      # hostnames such as doop.coollab.dev are unaffected.
      services.caddy = {
        enable = true;
        package = pkgs.caddy.withPlugins {
          plugins = [ "github.com/caddy-dns/cloudflare@v0.2.4" ];
          hash = "sha256-tubXIDCJnO2mvdnPlZclwDhNGaeeYLSt7lnni3+pXDo=";
        };
        globalConfig = ''
          email me@christopher2k.dev
          acme_dns cloudflare {
            api_token {env.CLOUDFLARE_API_TOKEN}
          }
        '';
        extraConfig = ''
          ${lib.concatMapStringsSep "\n\n" (
            backend: ''
              ${backend.name}.coollab.dev {
                reverse_proxy http://${backend.address}:${toString backend.port}
              }
            ''
          ) backends}
        '';
      };

      systemd.services.caddy.serviceConfig.EnvironmentFile = "/run/secrets/cloudflare-api-token";
    };
  })

  {
    # The sops-install-secrets manifest looks the owner up on the host,
    # so the caddy user must exist there too (not only in the container).
    users.users.caddy = {
      isSystemUser = true;
      group = "caddy";
      home = "/var/lib/caddy";
    };
    users.groups.caddy.gid = 10020;

    clan.core.vars.generators.cloudflare-api-token = {
      files."cloudflare-api-token" = {
        secret = true;
        owner = "caddy";
        group = "caddy";
        mode = "0400";
      };

      prompts."cloudflare-api-token" = {
        description = "Cloudflare API token (Zone:DNS:Edit for coollab.dev)";
        type = "hidden";
        persist = true;
      };

      runtimeInputs = [ pkgs.coreutils ];

      script = ''
        printf 'CLOUDFLARE_API_TOKEN=%s\n' "$(cat "$prompts/cloudflare-api-token")" > "$out/cloudflare-api-token"
      '';
    };
  }
]
