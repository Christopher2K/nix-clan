{
  # Ensure this is unique among all clans you want to use.
  meta.name = "coollab";
  meta.domain = "coollab.dev";

  inventory.machines = {
    nixosvm = {
      deploy.targetHost = "root@nixosvm.lan";
      tags = [ "virtual" ];
    };

    lab-2 = {
      tags = [ "server" "storage" ];
    };
  };

  inventory.instances = {
    internet = {
      roles.default.machines."lab-2" = {
        settings.host = "192.168.1.13";
        settings.user = "root";
      };
    };

    sshd = {
      roles.server.tags.all = { };
      roles.server.settings.authorizedKeys = {
        "admin-machine-1" =
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII/oNZxZ3Gwb8oVNwd2UdGJeXlkqYut1K2ViHNY8omkq";
      };
    };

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

  machines = {
  };
}
