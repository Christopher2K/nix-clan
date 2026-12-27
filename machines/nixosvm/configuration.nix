{ config, pkgs, ... }:

{
  imports = [ ./hardware-configuration.nix ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelParams = [
    "console=tty0"
    "console=ttyS0,115200n8"
  ];

  networking.hostName = "nixosvm";
  networking.useDHCP = true;
  time.timeZone = "America/New_York";

  services.qemuGuest.enable = true;
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };

  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQClU5SzXArm1rhIFoO9LPFt1pEL48XwIheU7bki77o3/0E9xJJjyEnU1zSLBNep1uoHnuHCq1suHNQIPXq9Exbjr39Hd73eHKYbjuahtyzIO76kcUbjCAKsWUEO7NT3BrB3w1t6pwAkXMDTZ4AFVF4oZRrZFPNCfnVuPy5IopM392SK2yLjWwUzoU6zB1SM9cTKkjXEM1KPZ70Fa2E28STZFsNSH2GHUNHvw8sBOxhYt3EiqtFZGL7q1gXKUz+n7EH4eLNf9k+Z7tEtdRQpcZYwvja8PVqaVUGHxD4s0LgDzeXjjUZrSF737COK3WFAg2lSh4njy9tk8IsfuX85aIyxlBdTX+uASTxjzNwGam3M7rSKo0RKBLiPZHLBVZgPCCCa8x+HfdDlDadi2RoF+sZscYcXimaMJH08JxceTVOvrZjYr0gTXBQIb2liuKa20dwvbCRmch9xIuGKrITOejhGjKwMt+YZRDdcgkj0zZB5H42OEJJjf6Z/8Ddki5aifwp8HgU2pHQWb7ubG21O3iYStlwWPcFgjdLdqiWUtpnsgFbI7c9OD4wkT1JD0EWUS9qLyBY4dtI7UG1R5V8OQZqtE1mAx4B0fHtm2+fevb4GWZA4FMuO7FmTfH2Z3nE5UT6O90CGoLVY3oPUVNqBTugsnL/Gi4phkd/nWjsAnpqUxw== root@proxmox1"
  ];

  environment.systemPackages = with pkgs; [
    curl
    git
    htop
    vim
    neovim
    rbw
  ];

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  system.stateVersion = "26.11";
}
