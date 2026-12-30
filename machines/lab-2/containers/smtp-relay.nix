{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.smtp-relay;
  localAddress = service.address;
  hostName = service.hostName;
  mailpitUid = 10003;
  mailpitGid = 10003;
  trustedNetworks = [
    "127.0.0.0/8"
    "[::1]/128"
    "${network.lan.network}/${toString network.lan.prefixLength}"
  ];
in
lib.mkMerge [
  (containerLib.mkBridgeContainer {
    name = "smtp-relay";
    localAddress = "${localAddress}/${toString network.lan.prefixLength}";
    machineHostName = service.machineHostName;
    stateVersion = config.system.stateVersion;

    storage.directories = [
      {
        path = "postfix";
        uid = 0;
        gid = 0;
        mode = "0755";
      }
      {
        path = "mailpit";
        uid = mailpitUid;
        gid = mailpitGid;
        mode = "0700";
      }
    ];

    bindMounts = {
      "/var/lib/postfix" = {
        hostPath = "/storage/containers/smtp-relay/postfix";
        isReadOnly = false;
      };
      "/var/lib/mailpit" = {
        hostPath = "/storage/containers/smtp-relay/mailpit";
        isReadOnly = false;
      };
      "/run/secrets/postfix-sasl-passwd" = {
        hostPath = config.clan.core.vars.generators.smtp2go-relay.files.sasl-passwd.path;
        isReadOnly = true;
      };
      "/run/secrets/mailpit-ui-auth" = {
        hostPath = config.clan.core.vars.generators.mailpit-ui.files.ui-auth.path;
        isReadOnly = true;
      };
    };

    config = {
      networking.firewall.interfaces.eth0.allowedTCPPorts = [
        25
        8025
      ];

      users = {
        groups.mailpit.gid = mailpitGid;
        users.mailpit = {
          uid = mailpitUid;
          group = "mailpit";
          isSystemUser = true;
          home = "/var/lib/mailpit";
          createHome = false;
        };
      };

      services.mailpit.instances.archive = {
        label = "Coollab";
        listen = "${localAddress}:8025";
        smtp = "127.0.0.1:1025";
        database = "mailpit.db";
        max = 500;
        max-age = "30d";
        allowed-hosts = hostName;
        ui-auth-file = "%d/mailpit-ui-auth";
        disable-version-check = true;
        block-remote-css-and-fonts = true;
      };

      systemd.services.mailpit-archive.serviceConfig = {
        DynamicUser = lib.mkForce false;
        User = "mailpit";
        Group = "mailpit";
        LoadCredential = "mailpit-ui-auth:/run/secrets/mailpit-ui-auth";
      };

      services.postfix = {
        enable = true;
        setSendmail = false;
        transport = "mailpit.local mailpit:[127.0.0.1]:1025\n";

        settings.main = {
          myhostname = hostName;
          mydomain = "coollab.dev";
          myorigin = "notifications.coollab.dev";
          mydestination = [ ];
          mynetworks = trustedNetworks;
          local_transport = "error:local delivery is disabled";

          relayhost = [ "[mail.smtp2go.com]:587" ];
          smtp_sasl_auth_enable = true;
          smtp_sasl_password_maps = "texthash:/run/secrets/postfix-sasl-passwd";
          smtp_sasl_security_options = "noanonymous";
          smtp_tls_security_level = "verify";

          smtpd_relay_restrictions = "permit_mynetworks,reject_unauth_destination";
          disable_vrfy_command = true;
          always_bcc = "archive@mailpit.local";
        };

        settings.master.mailpit = {
          command = "smtp";
          args = [
            "-o"
            "smtp_tls_security_level=none"
            "-o"
            "smtp_sasl_auth_enable=no"
          ];
        };
      };
    };
  })

  {
    users = {
      groups = {
        postfix.gid = config.ids.gids.postfix;
        mailpit.gid = mailpitGid;
      };
      users = {
        postfix = {
          uid = config.ids.uids.postfix;
          group = "postfix";
          isSystemUser = true;
          home = "/var/lib/postfix";
          createHome = false;
        };
        mailpit = {
          uid = mailpitUid;
          group = "mailpit";
          isSystemUser = true;
          home = "/var/lib/mailpit";
          createHome = false;
        };
      };
    };

    clan.core.vars.generators.smtp2go-relay = {
      files.sasl-passwd = {
        secret = true;
        owner = "postfix";
        group = "postfix";
        mode = "0440";
      };

      prompts = {
        smtp-username = {
          description = "SMTP2GO SMTP username for the coollab Postfix relay";
          type = "line";
          persist = false;
        };
        smtp-password = {
          description = "SMTP2GO SMTP password for the coollab Postfix relay";
          type = "hidden";
          persist = false;
        };
      };

      runtimeInputs = [ pkgs.coreutils ];

      script = ''
        username="$(cat "$prompts/smtp-username")"
        password="$(cat "$prompts/smtp-password")"
        printf '[mail.smtp2go.com]:587 %s:%s\n' "$username" "$password" > "$out/sasl-passwd"
      '';
    };

    clan.core.vars.generators.mailpit-ui = {
      files.ui-auth = {
        secret = true;
        owner = "root";
        group = "root";
        mode = "0400";
      };

      runtimeInputs = [ pkgs.openssl ];

      script = ''
        password="$(openssl rand -hex 24)"
        printf 'admin:%s\n' "$password" > "$out/ui-auth"
      '';
    };
  }
]
