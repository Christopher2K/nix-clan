{ inputs, pkgs, ... }:

{
  packages = [
    inputs.clan-core.packages.${pkgs.stdenv.hostPlatform.system}.clan-cli
  ];
}
