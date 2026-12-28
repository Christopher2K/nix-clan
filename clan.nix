{
  # Ensure this is unique among all clans you want to use.
  meta.name = "coollab";
  meta.domain = "coollab.dev";

  inventory.machines = {
    # Define machines here.
    nixosvm = {
      deploy.targetHost = "root@nixosvm.lan";
      tags = [ "virtual" ];
    };
  };

  inventory.instances = {

    internet = {
      roles.default.machines."lab-2" = {
        settings.host = "192.168.1.13";
        settings.user = "root";
      };
    };

    # Docs: https://clan.lol/docs/services/official/sshd
    # SSH service for secure remote access to machines.
    # Generates persistent host keys and configures authorized keys.
    sshd = {
      roles.server.tags.all = { };
      roles.server.settings.authorizedKeys = {
        # Insert the public key that you want to use for SSH access.
        # All keys will have ssh access to all machines ("tags.all" means 'all machines').
        # Alternatively set 'users.users.root.openssh.authorizedKeys.keys' in each machine
        "admin-machine-1" =
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII/oNZxZ3Gwb8oVNwd2UdGJeXlkqYut1K2ViHNY8omkq";
      };
    };

    # Docs: https://clan.lol/docs/unstable/services/official/users
    # Root password management for all machines.
    user-root = {
      module.name = "users";
      roles.default.tags.all = { };
      roles.default.settings = {
        user = "root";
        prompt = true;
      };
    };

    user-christopher = {
      module.name = "users";
      roles.default.machines."lab-2" = { };
      roles.default.tags = [ "all" ];
      roles.default.settings = {
        user = "christopher";
        groups = [ "wheel" ];
      };
    };
  };

  # Additional NixOS configuration can be added here.
  # machines/server/configuration.nix will be automatically imported.
  # See: https://clan.lol/docs/unstable/guides/inventory/autoincludes
  machines = {
    # test-machine = { config, ... }: {
    #   environment.systemPackages = [ pkgs.asciinema ];
    # };
  };
}
