{
  config,
  lib,
  pkgs,
  ...
}:

let
  containerLib = import ../../../modules/containers.nix { inherit lib; };
  network = import ../../../modules/network.nix;
  service = network.services.flaresolverr;
  localAddress = service.address;
  webPort = 8191;
in
containerLib.mkBridgeContainer {
  name = "flaresolverr";
  localAddress = "${localAddress}/${toString network.lan.prefixLength}";
  machineHostName = service.machineHostName;
  stateVersion = config.system.stateVersion;

  # Bind the host iGPU so Chromium's ANGLE/Vulkan renderer (Mesa) can use
  # it; without a /dev/dri it falls back to software llvmpipe.
  bindMounts = {
    "/dev/dri" = {
      hostPath = "/dev/dri";
      isReadOnly = true;
    };
  };

  config = {
    networking.firewall.interfaces.eth0.allowedTCPPorts = [ webPort ];

    # Stateless backend proxy for Prowlarr (browser profiles live in /run tmpfs).
    services.flaresolverr = {
      enable = true;
      package = pkgs.callPackage ../../../packages/flaresolverr/package.nix { };
      openFirewall = false;
      port = webPort;
    };

    # Give the DynamicUser service access to the bound /dev/dri/renderD128.
    systemd.services.flaresolverr.serviceConfig.SupplementaryGroups = [ "render" ];
    users.groups.render.gid = 303;

    # Head-full under Xvfb (not --headless=new): headless mode forces
    # --use-gl=disabled in the GPU process, so WebGL never activates.
    systemd.services.flaresolverr.environment = {
      HEADLESS = "false";
      DISPLAY = ":99";
    };
    # The separate Xvfb service below provides the display; the wrapper's
    # own Xvfb was exiting before Chromium could use it.
    systemd.services.flaresolverr.after = [ "xvfb-flaresolverr.service" ];
    systemd.services.flaresolverr.requires = [ "xvfb-flaresolverr.service" ];

    systemd.services.xvfb-flaresolverr = {
      description = "Xvfb for FlareSolverr";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        DynamicUser = true;
        RuntimeDirectory = "xvfb-flaresolverr";
        ExecStart = "${pkgs.xvfb}/bin/Xvfb :99 -screen 0 1920x1080x24 -ac -nolisten tcp";
      };
    };


  };
}
