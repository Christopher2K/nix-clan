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
    lab-1 = {
      address = "192.168.1.50";
    };
    lab-2 = {
      address = "192.168.1.51";
    };
  };

  services = {
    haos = {
      address = "192.168.1.100";
      host = "lab-1";
      machineHostName = "haos";
      macAddress = "02:FA:57:AB:E9:82";
    };

    omniroute = {
      address = "192.168.1.101";
      host = "lab-1";
      machineHostName = "omniroute";
      hostName = "omniroute.coollab.dev";
    };

    nextcloud = {
      address = "192.168.1.102";
      host = "lab-1";
      machineHostName = "nextcloud";
      hostName = "cloud.coollab.dev";
    };

    immich = {
      address = "192.168.1.103";
      host = "lab-1";
      machineHostName = "immich";
      hostName = "photos.coollab.dev";
    };

    smtp-relay = {
      address = "192.168.1.104";
      host = "lab-1";
      machineHostName = "smtp-relay";
      hostName = "smtp.coollab.dev";
    };

    vaultwarden = {
      address = "192.168.1.105";
      host = "lab-1";
      machineHostName = "vaultwarden";
      hostName = "vaultwarden.toyger-bass.ts.net";
    };

    doop = {
      address = "192.168.1.106";
      host = "lab-1";
      machineHostName = "doop";
      hostName = "doop.coollab.dev";
    };

    executor = {
      address = "192.168.1.107";
      host = "lab-1";
      machineHostName = "executor";
      hostName = "executor.coollab.dev";
    };

    kavita = {
      address = "192.168.1.108";
      host = "lab-2";
      machineHostName = "kavita";
      hostName = "kavita.toyger-bass.ts.net";
    };

    jellyfin = {
      address = "192.168.1.109";
      host = "lab-2";
      machineHostName = "jellyfin";
      hostName = "jellyfin.toyger-bass.ts.net";
    };

    transmission = {
      address = "192.168.1.110";
      host = "lab-1";
      machineHostName = "transmission";
      hostName = "transmission.toyger-bass.ts.net";
    };

    prowlarr = {
      address = "192.168.1.111";
      host = "lab-1";
      machineHostName = "prowlarr";
      hostName = "prowlarr.toyger-bass.ts.net";
    };

    radarr = {
      address = "192.168.1.112";
      host = "lab-1";
      machineHostName = "radarr";
      hostName = "radarr.toyger-bass.ts.net";
    };

    sonarr = {
      address = "192.168.1.113";
      host = "lab-1";
      machineHostName = "sonarr";
      hostName = "sonarr.toyger-bass.ts.net";
    };

    flaresolverr = {
      address = "192.168.1.114";
      host = "lab-1";
      machineHostName = "flaresolverr";
      hostName = "flaresolverr.lan";
    };

    bazarr = {
      address = "192.168.1.115";
      host = "lab-1";
      machineHostName = "bazarr";
      hostName = "bazarr.toyger-bass.ts.net";
    };

    readarr = {
      address = "192.168.1.116";
      host = "lab-1";
      machineHostName = "readarr";
      hostName = "readarr.toyger-bass.ts.net";
    };

    seerr = {
      address = "192.168.1.117";
      host = "lab-1";
      machineHostName = "seerr";
      hostName = "seerr.toyger-bass.ts.net";
    };

    sabnzbd = {
      address = "192.168.1.118";
      host = "lab-1";
      machineHostName = "sabnzbd";
      hostName = "sabnzbd.toyger-bass.ts.net";
    };

    coollab-https = {
      address = "192.168.1.119";
      host = "lab-1";
      machineHostName = "coollab-https";
      hostName = "coollab-https.toyger-bass.ts.net";
    };
  };
}
