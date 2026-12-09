{ config, lib, pkgs, primaryUser, hostName, minimalAgentSetup, meetingsDeskPackage, ... }:
let
  grokBotPackage = pkgs.callPackage ../../packages/grok-bot.nix { };
  rakazoPackage = pkgs.callPackage ../../packages/rakazo.nix { };
  herdrAppPackage = pkgs.callPackage ../../packages/herdr-app.nix { };
in
{
  imports = lib.optionals (!minimalAgentSetup) [
    ./agent-instructions.nix
  ] ++ lib.optionals (hostName == "servidor-principal") [
    ./herdr-server.nix
  ] ++ [
    ./celluloid.nix
    ./clipboard.nix
    ./dank-material-shell.nix
    ./development.nix
    ./kanshi.nix
    ./mpv.nix
    ./niri.nix
    ./query-on.nix
    ./screen-recording.nix
    ./screenshot.nix
    ./terminal.nix
    ./udiskie.nix
    ./wallpaper.nix
    ./xcompose.nix
    ./zed.nix
  ];

  home = {
    username = primaryUser;
    homeDirectory = "/home/${primaryUser}";
    stateVersion = "26.05";

    # Keep login shells independent from installer-generated environment
    # files. Some tools place an optional env script under ~/.local/bin; if
    # that file later disappears, sourcing it from ~/.profile aborts greetd's
    # Niri session before the compositor can start.
    sessionPath = [ "$HOME/.local/bin" ];

    file.".profile" = {
      force = true;
      text = ''
        # Managed by Home Manager. User executables under ~/.local/bin are
        # added to PATH through home.sessionPath.
      '';
    };

    # Keep the launcher current after user-only Home Manager activation,
    # even while /etc/profiles/per-user still belongs to the older system.
    file.".local/bin/grok-bot" = lib.mkIf (hostName == "zenbook") {
      source = "${grokBotPackage}/bin/grok-bot";
    };

    file.".local/bin/rakazo" = lib.mkIf (hostName == "zenbook") {
      source = "${rakazoPackage}/bin/rakazo";
    };

    packages = with pkgs; [
      celluloid
      eog
      gnupg
      gws
      (google-chrome.override {
        # Chrome's Wayland text-input-v3 path ignores the custom XCompose
        # sequence that maps dead acute + c to c-cedilla.
        commandLineArgs = "--disable-features=WaylandTextInputV3";
      })
      localsend
      losslesscut
      papers
      spotify
      unzip
      zed-editor
    ] ++ lib.optionals (hostName == "zenbook") [
      grokBotPackage
      herdrAppPackage
      rakazoPackage
      meetingsDeskPackage
    ];

    sessionVariables = {
      EDITOR = "hx";
      BROWSER = "google-chrome-stable";
      XDG_CURRENT_DESKTOP = "niri";
      XDG_SESSION_TYPE = "wayland";
      XDG_SESSION_DESKTOP = "niri";
    };

    pointerCursor = {
      enable = true;
      gtk.enable = true;
      size = 24;
      name = "Adwaita";
      package = pkgs.adwaita-icon-theme;
    };
  };

  xdg.dataFile."applications/grok-bot.desktop" = lib.mkIf (hostName == "zenbook") {
    source = "${grokBotPackage}/share/applications/grok-bot.desktop";
  };

  xdg.dataFile."icons/hicolor/1024x1024/apps/grok-bot.png" = lib.mkIf (hostName == "zenbook") {
    source = "${grokBotPackage}/share/icons/hicolor/1024x1024/apps/grok-bot.png";
  };

  xdg.dataFile."applications/rakazo.desktop" = lib.mkIf (hostName == "zenbook") {
    source = "${rakazoPackage}/share/applications/rakazo.desktop";
  };

  xdg.dataFile."icons/hicolor/1024x1024/apps/rakazo.png" = lib.mkIf (hostName == "zenbook") {
    source = "${rakazoPackage}/share/icons/hicolor/1024x1024/apps/rakazo.png";
  };

  # The desktop portal uses this cache to discover OAuth callback handlers.
  home.activation.updateGrokBotDesktopDatabase = lib.mkIf (hostName == "zenbook") (
    lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      run ${pkgs.desktop-file-utils}/bin/update-desktop-database ${lib.escapeShellArg "${config.xdg.dataHome}/applications"}
    ''
  );

  programs.home-manager.enable = true;

  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      set fish_greeting
    '';
  };

  programs.starship = {
    enable = true;
    enableFishIntegration = true;
  };

  gtk = {
    enable = true;
    theme = {
      name = "adw-gtk3-dark";
      package = pkgs.adw-gtk3;
    };
    iconTheme = {
      name = "Papirus-Dark";
      package = pkgs.papirus-icon-theme;
    };
    font = {
      name = "Noto Sans";
      size = 11;
    };
    gtk3.extraConfig.gtk-application-prefer-dark-theme = 1;
    gtk4.extraConfig.gtk-application-prefer-dark-theme = 1;
  };

  dconf.settings = {
    "org/gnome/desktop/interface" = {
      color-scheme = "prefer-dark";
      gtk-theme = "adw-gtk3-dark";
      icon-theme = "Papirus-Dark";
    };
    "org/gtk/settings/file-chooser".sort-directories-first = true;
    "org/gnome/nautilus/preferences" = {
      default-folder-viewer = "list-view";
      show-hidden-files = true;
    };
  };

  xdg.userDirs = {
    enable = true;
    createDirectories = true;
  };

  # The ChatGPT desktop entry claims x-scheme-handler/http and
  # x-scheme-handler/https, so without an explicit default the desktop portal
  # picks it over Chrome and web links stop opening in the browser. Name the
  # browser handlers here so the choice does not depend on lookup order.
  xdg.mimeApps.defaultApplications = {
    "text/html" = [ "google-chrome.desktop" ];
    "application/xhtml+xml" = [ "google-chrome.desktop" ];
    "x-scheme-handler/http" = [ "google-chrome.desktop" ];
    "x-scheme-handler/https" = [ "google-chrome.desktop" ];
    "x-scheme-handler/about" = [ "google-chrome.desktop" ];
    "x-scheme-handler/unknown" = [ "google-chrome.desktop" ];
  } // lib.optionalAttrs (hostName == "zenbook") {
    "x-scheme-handler/grokbot" = [ "grok-bot.desktop" ];
    "x-scheme-handler/sand" = [ "grok-bot.desktop" ];
  };

}
