{
  inputs.nixpkgs.follows = "clan-core/nixpkgs";

  inputs.clan-core.url = "https://git.clan.lol/clan/clan-core/archive/26.05.tar.gz";

  inputs.nixpkgs-immich.url = "github:NixOS/nixpkgs/nixos-unstable";

  inputs.NixVirt = {
    url = "github:AshleyYakeley/NixVirt/v0.6.0";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      clan-core,
      ...
    }@inputs:
    let
      # Usage see: https://clan.lol/docs
      clan = clan-core.lib.clan {
        inherit self;
        imports = [ ./clan.nix ];
        specialArgs = { inherit inputs; };

        # Customize nixpkgs
        # pkgsForSystem =
        #   system:
        #   import nixpkgs {
        #     inherit system;
        #     config = {
        #       allowUnfree = true;
        #     };
        #     overlays = [];
        #   };
      };
    in
    {
      inherit (clan.config) nixosConfigurations nixosModules clanInternals;
      clan = clan.config;
      diskoConfigurations = {
        "lab-1-data" = import ./machines/lab-1/disko-data.nix;
        "lab-2-data" = import ./machines/lab-2/disko-data.nix;
      };
    };
}
