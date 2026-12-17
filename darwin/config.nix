{ config
, pkgs
, pkgs-unstable
, ...
}:

{
  imports = [
    ../modules/nvim.nix
    ./zsh.nix
  ];
  nix.settings.download-buffer-size = 524288000;
  system.stateVersion = 5;
  nix.enable = true;
  nixpkgs.config.allowUnfree = true;
  nix.package = pkgs.nix;
  nix.settings.experimental-features = "nix-command flakes";
  # No auto-upgrade on the Mac; only cleanup, Sunday evening: drop every generation but the
  # current one, then hard-link identical files. launchd runs a missed slot at the next wake.
  nix.gc = {
    automatic = true;
    interval = [ { Weekday = 0; Hour = 21; Minute = 30; } ];
    options = "--delete-old";
  };
  nix.optimise = {
    automatic = true;
    interval = [ { Weekday = 0; Hour = 22; Minute = 0; } ];
  };

  # Same as nixos/dk.nix: compromised eMudhra intermediates
  # (https://harry.id/blog/emudhra-ca-compromise-macos-curl). Drop once nixpkgs cacert is patched.
  security.pki.caCertificateBlacklist = [ "emSign ECC Root CA - G3" ];

  # sudo takes Touch ID instead of the password (so a rebuild is one touch). reattach
  # (pam_reattach) makes that work inside Rex panes and other multiplexers too.
  security.pam.services.sudo_local = {
    touchIdAuth = true;
    reattach = true;
  };
  environment.systemPackages = with pkgs; [
    zsh
    #needed for bash script
    findutils
  ];
  users.users.ezekiel = {
    name = "ezekiel";
    home = "/Users/ezekiel";
  };
  system.primaryUser = "ezekiel";
  fonts.packages = [
    pkgs.nerd-fonts.monofur
  ];

  system.startup.chime = false;

  system.defaults = {
    dock = {
      autohide = true;
      mru-spaces = true;
      wvous-bl-corner = 1;
      wvous-br-corner = 1;
      expose-animation-duration = 0.0;
      tilesize = 25;
      autohide-time-modifier = 0.0;
      static-only = true;
      launchanim = false;
      show-recents = false;
      orientation = "bottom";
      appswitcher-all-displays = true;
    };
    controlcenter = {
      BatteryShowPercentage = true;
    };
    menuExtraClock.Show24Hour = false;
    finder.QuitMenuItem = true;
    finder.FXPreferredViewStyle = "clmv";
    finder.FXEnableExtensionChangeWarning = false;
    finder.CreateDesktop = false;
    loginwindow.GuestEnabled = false;
    NSGlobalDomain.AppleInterfaceStyle = "Dark";
    NSGlobalDomain.KeyRepeat = 0;
    NSGlobalDomain.AppleSpacesSwitchOnActivate = true;
    NSGlobalDomain.AppleShowAllExtensions = true;
    NSGlobalDomain.AppleShowAllFiles = true;
    NSGlobalDomain.AppleICUForce24HourTime = false;
    NSGlobalDomain._HIHideMenuBar = false;
  };
  #for silicon needed so far
  environment.extraInit = ''
     #make sure brew is on the path for M1 
     if [[ $(uname -m) == 'arm64' ]]; then
         eval "$(/opt/homebrew/bin/brew shellenv)"
     fi
     # add Docker CLI to PATH if it exists
    if [ -d "/Applications/Docker.app/Contents/Resources/bin/" ]; then
      export PATH="$PATH:/Applications/Docker.app/Contents/Resources/bin/"
    fi
  '';
  environment.shells = [ pkgs.zsh ];

  homebrew = {
    enable = true;
    global.autoUpdate = true;
    casks = [
      "docker"
      "chromium"
      "raycast"
      "zen-browser"
      "slack"
      "ghostty"
      "tailscale-app"
      # SSH keys in the Secure Enclave, Touch ID per use; forwarded to the desktop so its sudo
      # takes a fingerprint on the Mac (security.pam.sshAgentAuth in nixos/dk.nix).
      "secretive"
      # Local IMAP/SMTP for Proton Mail, so scripts and agents can sort the inbox.
      "proton-mail-bridge"
    ];
    brews = [
      "zellij"
      "direnv"
      # Go lives outside Nix on macOS so it tracks upstream releases
      # (see modules/nvim.nix); the editor tools come from `go-tools-install`.
      "go"
      "golangci-lint"
      # OpenCode (configs/opencode.nix): Homebrew has new releases days before nixpkgs.
      "opencode"
    ];
  };
}
