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
    groups.smbshare = { };
    users.christopher.extraGroups = [ "smbshare" ];
  };

  services.samba = {
    enable = true;
    openFirewall = false;
    nmbd.enable = false;
    winbindd.enable = false;

    settings = {
      global = {
        workgroup = "WORKGROUP";
        "server string" = "lab-2";
        security = "user";
        "map to guest" = "Never";
        "server min protocol" = "SMB2";
        interfaces = "lo br0";
        "bind interfaces only" = "yes";
        "hosts allow" = "127.0.0.1 192.168.1.0/24";
      };

      share = {
        path = "/storage/share";
        comment = "lab-2 file share";
        browseable = "yes";
        "read only" = "no";
        "guest ok" = "no";
        "valid users" = "christopher";
        "force group" = "smbshare";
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
      "d /storage/share 0770 christopher smbshare -"
    ];

    services = {
      samba-smbd.unitConfig.RequiresMountsFor = lib.mkForce "/var/lib/samba /storage/share";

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
