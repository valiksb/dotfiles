#!/usr/bin/env bash
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
ln -sfn "$DIR" ~/.dotfiles
# --impure lets the flake read ~/.config/dotfiles/local.nix at eval time.
exec sudo darwin-rebuild switch --flake ~/.dotfiles#mac --impure
