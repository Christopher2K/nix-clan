{
  config,
  lib,
  pkgs,
  ...
}:
let
  passwordPath = config.clan.core.vars.generators.samba-christopher.files.password.path;
in
{
  users = {
    # The Kavita library lives under the kavita group (10006) so files dropped
    # over SMB are readable by the Kavita service user.
    groups.kavita.members = [ "christopher" ];
  };

  services.samba = {
    enable = true;
    openFirewall = false;
    nmbd.enable = false;
    winbindd.enable = false;

    settings = {
      global = {
        workgroup = "WORKGROUP";
        "server string" = "lab-1";
        security = "user";
        "map to guest" = "Never";
        "server min protocol" = "SMB2";
        interfaces = "lo br0";
        "bind interfaces only" = "yes";
        "hosts allow" = "127.0.0.1 192.168.1.0/24";
      };

      books = {
        path = "/storage/books/kavita/library";
        comment = "Kavita library";
        browseable = "yes";
        "read only" = "no";
        "guest ok" = "no";
        "valid users" = "christopher";
        "force group" = "kavita";
        "create mask" = "0660";
        "directory mask" = "0770";
        "force create mode" = "0660";
        "force directory mode" = "0770";
      };
    };
  };

  networking.firewall.interfaces.br0.allowedTCPPorts = [ 445 ];

  systemd = {
    tmpfiles.rules = [
      "d /storage/books/kavita/library 2770 kavita kavita -"
    ];

    services = {
      samba-smbd.unitConfig.RequiresMountsFor = lib.mkForce "/var/lib/samba /storage/books/kavita/library";

      samba-christopher-password = {
        description = "Set Christopher's Samba password from Clan vars";
        requiredBy = [ "samba-smbd.service" ];
        before = [ "samba-smbd.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          UMask = "0077";
          ExecStart = pkgs.writeShellScript "samba-christopher-password" ''
            password="$(${pkgs.coreutils}/bin/cat ${passwordPath})"
            ${pkgs.coreutils}/bin/printf '%s\n%s\n' "$password" "$password" \
              | ${pkgs.samba}/bin/smbpasswd -a -s christopher
          '';
        };
      };
    };
  };

  clan.core.vars.generators.samba-christopher = {
    files.password = {
      secret = true;
      mode = "0400";
    };

    runtimeInputs = [ pkgs.openssl ];
    script = ''
      openssl rand -hex 32 > "$out/password"
    '';
  };
}
