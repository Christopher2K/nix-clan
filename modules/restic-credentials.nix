{ pkgs, ... }:
{
  clan.core.vars.generators.restic-backup = {
    share = true;

    files = {
      repository-password = {
        secret = true;
        mode = "0400";
      };
      ssh-private-key = {
        secret = true;
        mode = "0400";
      };
      ssh-public-key = {
        secret = false;
        mode = "0400";
      };
    };

    runtimeInputs = [
      pkgs.openssh
      pkgs.openssl
    ];

    script = ''
      openssl rand -hex 32 > "$out/repository-password"
      ssh-keygen -q -t ed25519 -N "" -C "restic-backup" -f "$out/ssh-private-key"
      mv "$out/ssh-private-key.pub" "$out/ssh-public-key"
    '';
  };
}
