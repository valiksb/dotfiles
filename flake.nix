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
      # Derive the macOS username at evaluation time so no file needs to be edited.
      # darwin-rebuild runs under sudo (which resets USER to root but sets SUDO_USER
      # to the invoking user), so prefer SUDO_USER when non-empty; fall back to USER.
      # Requires --impure (already passed by rebuild.sh and bootstrap.sh).
      user =
        let
          sudoUser = builtins.getEnv "SUDO_USER";
          envUser  = builtins.getEnv "USER";
          resolved = if sudoUser != "" then sudoUser else envUser;
        in
        if resolved == "" || resolved == "root"
        then throw "Cannot derive macOS username: neither SUDO_USER nor USER is set to a non-root user. Run darwin-rebuild via sudo so that SUDO_USER is set, or set USER to your macOS username."
        else resolved;
      # Optional local overrides: personal NAS settings, folder paths, extra Claude
      # permissions. Copy the template from README.md "Local configuration" section
      # to ~/.config/dotfiles/local.nix and fill in your values.
      # When the file or one of its sections is absent the config still builds;
      # features that depend on the missing values are simply disabled.
      localConfigPath = "/Users/${user}/.config/dotfiles/local.nix";
      localConfig = if builtins.pathExists localConfigPath
                    then import localConfigPath
                    else {};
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
            home-manager.extraSpecialArgs = { inherit user; };
            home-manager.users.${user} = import ./home.nix;
          }
        ];
      };
    };
}
