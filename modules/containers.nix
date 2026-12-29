{ lib }:

let
  mkContainerStorage =
    {
      name,
      directories ? [ ],
      mountUnit ? "storage-containers.mount",
    }:
    let
      root = "/storage/containers/${name}";
      directoryRule =
        {
          path,
          uid,
          gid,
          mode ? "0750",
        }:
        "d ${root}/${path} ${mode} ${toString uid} ${toString gid} -";
    in
    {
      systemd = {
        tmpfiles.rules = [
          "d /storage/containers 0750 root root -"
          "d ${root} 0750 root root -"
        ]
        ++ map directoryRule directories;

        services."container@${name}" = {
          after = [ mountUnit ];
          requires = [ mountUnit ];
        };
      };
    };

  mkBridgeContainer =
    {
      name,
      localAddress,
      config ? { },
      bindMounts ? { },
      storage ? null,
      autoStart ? true,
      privateUsers ? "no",
      hostBridge ? "br0",
      gateway ? "192.168.1.1",
      stateVersion ? "26.05",
    }:
    let
      defaults = {
        networking = {
          hostName = name;
          useDHCP = false;
          useHostResolvConf = false;
          defaultGateway = {
            address = gateway;
            interface = "eth0";
          };
          nameservers = [ gateway ];
          firewall.enable = true;
        };

        services = {
          resolved.enable = true;
          openssh = {
            enable = true;
            settings = {
              PasswordAuthentication = false;
              KbdInteractiveAuthentication = false;
              PermitRootLogin = "prohibit-password";
            };
          };
        };

        users.users.root.openssh.authorizedKeys.keys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAII/oNZxZ3Gwb8oVNwd2UdGJeXlkqYut1K2ViHNY8omkq admin-machine-1"
        ];

        system.stateVersion = stateVersion;
      };

      storageConfig =
        if storage == null then
          { }
        else
          mkContainerStorage (
            {
              inherit name;
            }
            // storage
          );
    in
    storageConfig
    // {
      containers.${name} = {
        inherit
          autoStart
          privateUsers
          hostBridge
          localAddress
          bindMounts
          ;

        privateNetwork = true;
        config = lib.recursiveUpdate defaults config;
      };
    };
in
{
  inherit mkBridgeContainer mkContainerStorage;
}
