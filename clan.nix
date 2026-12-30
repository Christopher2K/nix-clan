let
  keys = import ./modules/keys.nix;
  network = import ./modules/network.nix;
in
{
  meta.name = "coollab";
  meta.domain = "coollab.dev";

  inventory.machines = {
    lab-1 = {
      tags = [
        "server"
        "storage"
      ];
    };
  };

  inventory.instances = {
    internet = {
      roles.default.machines."lab-1" = {
        settings.host = network.hosts.lab-1.address;
        settings.user = "root";
      };

      roles.default.machines."lab-2" = {
        settings.host = network.hosts.lab-2.address;
        settings.user = "root";
      };
    };

    sshd = {
      roles.server.tags.all = { };
      roles.server.settings.authorizedKeys = keys.admin;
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
      roles.default = {
        machines = {
          "lab-1" = { };
          "lab-2" = { };
        };
        tags = [ "all" ];
        settings.user = "christopher";
        settings.groups = [ "wheel" ];
      };
    };
  };
}
