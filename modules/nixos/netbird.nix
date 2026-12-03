{ pkgs, nixpkgs-unstable, ... }:
let
  # nixos-26.05 ships NetBird 0.71 and unstable 0.83; both packages are the
  # unstable recipe rebuilt at the latest upstream tag.
  unstablePkgs = nixpkgs-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
  version = "0.84.1";
  # The UI's pnpm lockfile is unchanged since 0.83.2, so pnpmDeps keeps the
  # unstable hash (it already fetches from this src).
  withLatestNetbird = pkg: pkg.overrideAttrs {
    inherit version;
    src = pkgs.fetchFromGitHub {
      owner = "netbirdio";
      repo = "netbird";
      tag = "v${version}";
      hash = "sha256-M1ATAwUM9JAXXzX8zjlfOs4r7cIto287rXYOgoWnxkM=";
    };
    vendorHash = "sha256-PVwfCc3U3Px1IYafpkoC9GRdurwFlysmokO7IQWxbiE=";
  };
in {
  # The 26.05 module rewrites the desktop entry of the old GTK UI; the
  # unstable one matches the Wails UI that NetBird ships since 0.83.
  disabledModules = [ "services/networking/netbird.nix" ];
  imports = [ "${nixpkgs-unstable}/nixos/modules/services/networking/netbird.nix" ];

  # NetworkManager passes each Wi-Fi network's DNS servers to resolved. NetBird
  # can then register its domains per interface instead of retaining a stale
  # resolvconf upstream after roaming to a different network.
  services.resolved.enable = true;

  services.netbird = {
    enable = true;
    package = withLatestNetbird unstablePkgs.netbird;
    ui = {
      enable = true;
      package = withLatestNetbird unstablePkgs.netbird-ui;
    };

    # Authentication stays local to the machine; only the Driva management
    # endpoint is part of the public configuration.
    # NetBird (0.71 through 0.84) stores net/url.URL values as JSON objects
    # rather than strings in config.json.
    clients.default.config.ManagementURL = {
      Scheme = "https";
      Host = "netbird.driva.io:443";
    };
  };
}
