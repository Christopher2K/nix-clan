let
  gateway = "192.168.1.1";
in
{
  lan = {
    network = "192.168.1.0";
    prefixLength = 24;
    inherit gateway;
    nameservers = [ gateway ];
  };

  hosts = {
    lab-2 = {
      address = "192.168.1.13";
    };
  };

  services = {
    haos = {
      address = "192.168.1.100";
      host = "lab-2";
      machineHostName = "haos";
      macAddress = "02:FA:57:AB:E9:82";
    };

    omniroute = {
      address = "192.168.1.101";
      host = "lab-2";
      machineHostName = "omniroute";
      hostName = "omniroute.coollab.dev";
    };

    nextcloud = {
      address = "192.168.1.102";
      host = "lab-2";
      machineHostName = "nextcloud";
      hostName = "cloud.coollab.dev";
    };

    immich = {
      address = "192.168.1.103";
      host = "lab-2";
      machineHostName = "immich";
      hostName = "photos.coollab.dev";
    };

    smtp-relay = {
      address = "192.168.1.104";
      host = "lab-2";
      machineHostName = "smtp-relay";
      hostName = "smtp.coollab.dev";
    };

    vaultwarden = {
      address = "192.168.1.105";
      host = "lab-2";
      machineHostName = "vaultwarden";
      hostName = "vaultwarden.toyger-bass.ts.net";
    };

    doop = {
      address = "192.168.1.106";
      host = "lab-2";
      machineHostName = "doop";
      hostName = "doop.coollab.dev";
    };

    executor = {
      address = "192.168.1.107";
      host = "lab-2";
      machineHostName = "executor";
      hostName = "executor.coollab.dev";
    };
  };
}
