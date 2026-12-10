{ user, localConfig, pkgs, ... }:

let
  # Photos mount and export agents - only constructed when localConfig is present.
  photosAgents = if localConfig == null then {} else
    let
      # NetFSMountURLSync is the same API Finder uses to mount network shares.
      # Passing nil for user and password delegates credential lookup to NetFS,
      # which reads the matching Keychain entry stored when the user connects once
      # via Finder (see README "NAS photo mount and export").
      # MountAtMountDir mounts at the exact mountDir path rather than below it, and
      # UIOption=NoUI makes a missing Keychain entry fail fast instead of prompting.
      # Reference: NetFS.framework NetFSMountURLSync(3), available since macOS 10.6.
      # Requires /usr/bin/swift (Xcode Command Line Tools).
      netfsMountHelper = pkgs.writeText "photos-netfs-mount.swift" ''
        import Foundation
        import NetFS
        let server = URL(string: "smb://${localConfig.nas.photosUser}@${localConfig.nas.host}/${localConfig.nas.photosShare}")!
        let mountAt = URL(fileURLWithPath: "${localConfig.nas.photosMountPath}")
        // nil user/password -> NetFS reads the matching Keychain entry; no secret in args or env
        let openOptions = NSMutableDictionary()
        openOptions["UIOption"] = "NoUI"
        let mountOptions = NSMutableDictionary()
        mountOptions["MountAtMountDir"] = true
        let rc = NetFSMountURLSync(server as CFURL, mountAt as CFURL, nil, nil,
                                   openOptions as CFMutableDictionary, mountOptions as CFMutableDictionary, nil)
        if rc != 0 { fputs("NetFSMountURLSync failed: \(rc)\n", stderr); exit(1) }
      '';

      photosMount = pkgs.writeShellScript "photos-mount" ''
        export PATH="/sbin:/usr/sbin:/usr/bin:/bin"

        waited=0
        until /sbin/route -n get default >/dev/null 2>&1 || [ "$waited" -ge 60 ]; do
          sleep 5
          waited=$((waited + 5))
        done

        mount_point="${localConfig.nas.photosMountPath}"

        if [ ! -d "$mount_point" ]; then
          mkdir -p "$mount_point"
        fi

        if /sbin/mount | grep -qF " on $mount_point "; then
          echo "Already mounted at $mount_point"
          exit 0
        fi

        # Mount via NetFS API (reads Keychain; no password in args, env, or logs).
        /usr/bin/swift ${netfsMountHelper}
      '';
    in
    {
      photos-mount = {
        command = "${photosMount}";
        serviceConfig = {
          RunAtLoad = true;
          KeepAlive = false;
          StandardOutPath = "/Users/${user}/Library/Logs/photos-mount.log";
          StandardErrorPath = "/Users/${user}/Library/Logs/photos-mount.log";
        };
      };

      photos-export = {
        script = ''
          export PATH="/Users/${user}/.local/bin:/etc/profiles/per-user/${user}/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
          ${photosMount} >>"/Users/${user}/Library/Logs/photos-mount.log" 2>&1 || true
          exec ${localConfig.folders.immichApp}/scripts/export_photos.sh
        '';
        serviceConfig = {
          StartCalendarInterval = [{ Hour = 2; Minute = 0; }];
          StandardOutPath = "/dev/null";
          StandardErrorPath = "/Users/${user}/Library/Logs/photos-export.log";
        };
      };
    };

  # Podman startup agent - only constructed when localConfig is present.
  podmanAgent = if localConfig == null then {} else {
    podman-login = {
      script = ''
        export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

        podman machine start 2>&1 || echo "podman machine start exited non-zero, continuing"

        echo "Starting TeslaMate..."
        ( cd ${localConfig.folders.teslaMate} && podman-compose up -d 2>&1 ) || \
          echo "TeslaMate failed to start, continuing"

        waited=0
        until route -n get default >/dev/null 2>&1 || [ "$waited" -ge 60 ]; do
          sleep 5
          waited=$((waited + 5))
        done
        if route -n get default >/dev/null 2>&1; then
          echo "Network is up after $waited seconds"
        else
          echo "Network not up after $waited seconds, starting Immich anyway"
        fi

        echo "Starting Immich..."
        ( cd ${localConfig.folders.immichApp} && podman-compose up -d 2>&1 ) || \
          echo "Immich failed to start, continuing"
      '';
      serviceConfig = {
        RunAtLoad = true;
        KeepAlive = false;
        StandardOutPath = "/Users/${user}/Library/Logs/podman-login.log";
        StandardErrorPath = "/Users/${user}/Library/Logs/podman-login.log";
      };
    };
  };
in

{
  # Determinate already manages the Nix daemon, so nix-darwin shouldn't.
  nix.enable = false;

  nixpkgs.config.allowUnfree = true;
  nixpkgs.hostPlatform = "aarch64-darwin"; # use x86_64-darwin for Intel CPU
  nixpkgs.overlays = [
    # Upstream tesla_auth hardcodes Linux GTK/webkitgtk deps (webkitgtk is broken
    # on darwin). On macOS it uses the system WebKit, so drop them.
    (final: prev: {
      tesla_auth = prev.tesla_auth.overrideAttrs (old: {
        nativeBuildInputs = final.lib.remove final.wrapGAppsHook3 old.nativeBuildInputs;
        buildInputs = [ ];
      });
    })
  ];

  system.primaryUser = user;
  users.users.${user} = {
    home = "/Users/${user}";
  };
  system.stateVersion = 6;
  system.defaults = {
    NSGlobalDomain = {
      AppleInterfaceStyle = "Dark";
      KeyRepeat = 2;          # fast key repeat
      InitialKeyRepeat = 15;  # short delay before repeat
      _HIHideMenuBar = false;
      AppleShowAllExtensions = true;
    };
    dock.autohide = true;
    finder.FXPreferredViewStyle = "Nlsv";  # list view by default
    finder.CreateDesktop = false;          # clean desktop
    trackpad.Clicking = true;              # tap to click
    CustomSystemPreferences."com.apple.controlcenter".AutoHideMenuBarOption = 3; # macOS 26: 3 = "Never" (always show menu bar)
  };
  system.activationScripts.extraActivation.text = ''
    sudo -u ${user} defaults -currentHost write com.apple.screensaver idleTime -int 300
  '';

  nix-homebrew = {
    enable = true;
    inherit user;
    autoMigrate = true;
  };
  homebrew = {
    enable = true;
    onActivation.cleanup = "zap";  # remove anything not listed here
    onActivation.autoUpdate = true;
    onActivation.extraFlags = [ "--force" ];
    brews = [
      "herdr"
      "node"
      "podman-compose"
      "treehouse"
      "terraform"
      "gh"
    ];
    casks = [
      "wezterm"
      "claude-code"
      "fluidvoice"
      "gcloud-cli"
    ];
  };

  launchd.user.agents = photosAgents // podmanAgent;
}
