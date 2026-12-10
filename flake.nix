{
  description = "dotfiles";

  inputs = {
    # Use `github:NixOS/nixpkgs/nixpkgs-26.05-darwin` to use Nixpkgs 26.05.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    # Use `github:nix-darwin/nix-darwin/nix-darwin-26.05` to use Nixpkgs 26.05.
    nix-darwin.url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    home-manager.url = "github:nix-community/home-manager/release-26.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
    brew-src = {
      url = "github:Homebrew/brew/6.0.20";
      flake = false;
    };
    nix-homebrew.inputs.brew-src.follows = "brew-src";
  };

  outputs = inputs@{ self, nix-darwin, nix-homebrew, home-manager, nixpkgs, ... }:
    let
      # The one username line to change if this isn't your machine.
      # bootstrap.sh offers to rewrite this for you if your macOS username differs.
      user = "valiksb";
      # Optional local overrides: personal NAS settings, folder paths, extra Claude
      # permissions. Copy the template from README.md "Local configuration" section
      # to ~/.config/dotfiles/local.nix and fill in your values.
      # When the file is absent the config still builds; features that depend on it
      # (photos agents, podman agent, extra permissions) are simply disabled.
      localConfigPath = "/Users/${user}/.config/dotfiles/local.nix";
      localConfig = if builtins.pathExists localConfigPath
                    then import localConfigPath
                    else null;
    in
    {
      darwinConfigurations."mac" = nix-darwin.lib.darwinSystem {
        specialArgs = { inherit user localConfig; };
        modules = [
          ./configuration.nix
          nix-homebrew.darwinModules.nix-homebrew
          home-manager.darwinModules.home-manager
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;
            home-manager.extraSpecialArgs = { inherit user localConfig; };
            home-manager.users.${user} = import ./home.nix;
          }
        ];
      };
    };
}
