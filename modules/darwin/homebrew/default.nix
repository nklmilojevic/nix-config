{
  config,
  hostName,
  isRemote,
  lib,
  ...
}:
{
  # Refresh Homebrew's API data before the bundle so `upgrade` sees new
  # versions. onActivation.autoUpdate does this inside `brew bundle`, but
  # after brew's auto-update the bundle no longer finds `mas` and every
  # masApps entry fails with "mas installation failed".
  system.activationScripts.homebrew.text = lib.mkBefore ''
    if [ -f "${config.homebrew.prefix}/bin/brew" ]; then
      echo >&2 "Homebrew update..."
      sudo --user=${config.system.primaryUser} --set-home "${config.homebrew.prefix}/bin/brew" update --quiet || true
    fi
  '';

  homebrew = {
    enable = true;
    onActivation.cleanup = "uninstall";
    onActivation.upgrade = true;

    # tart depends on softnet from the same tap. Trust given to a listed formula does not
    # cover its dependencies, and brew then refuses to load any formula, so trust this tap.
    taps = map (name: {
      inherit name;
      trusted = name == "openai/homebrew-tools";
    }) (builtins.attrNames config.nix-homebrew.taps);

    brews = [
      "defilantech/tap/llmkube"
    ]
    ++ lib.optionals isRemote [
      "llama.cpp"
      "openai/tools/tart"
    ];

    casks = [
      "1password"
      "antinote"
      "alfred"
      "balenaetcher"
      "brave-origin"
      "busycal"
      "calibre"
      "chatgpt"
      "claude"
      "cleanshot"
      "cloudflare-warp"
      "cryptomator"
      "daisydisk"
      "devutils"
      "discord"
      "firefox@developer-edition"
      "forklift"
      # "ghostty" # locally patched build, not managed by brew
      "gpg-suite"
      "nklmilojevic/freespin/freespin"
      "nklmilojevic/katamaran/katamaran"
      "hammerspoon"
      "iina"
      "little-snitch"
      "lunar"
      "maestral"
      "medis"
      "plex"
      "plexamp"
      "protonvpn"
      "rapidapi"
      "screen-studio"
      "slack"
      "syntax-highlight"
      "spotify"
      "tablepro"
      "telegram"
      "thaw"
      "viber"
      "vlc"
      "vorssaint"
      "whatsapp"
      "zed"
      "zoom"
    ]
    ++ lib.optionals isRemote [
      "defilantech/tap/llmkube-metal-agent"
    ];

    masApps = {
      "1Password for Safari" = 1569813296;
      "Amphetamine" = 937984704;
      "Anybox" = 1593408455;
      "CARROT Weather" = 993487541;
      "Cascadea" = 1432182561;
      "Developer" = 640199958;
      "Home Assistant" = 1099568401;
      "Hover for Safari" = 1540705431;
      "FSNotes" = 1277179284;
      "iMovie" = 408981434;
      "Kagi for Safari" = 1622835804;
      "Keynote" = 361285480;
      "Logic Pro" = 634148309;
      "MacPacker" = 6473273874;
      "MQTT Explorer" = 1455214828;
      "Numbers" = 361304891;
      "NZBVortex 3" = 914250185;
      "Pages" = 361309726;
      "Parcel" = 375589283;
      "Pixelmator Pro" = 1289583905;
      "Presentify" = 1507246666;
      "Sink It" = 6449873635;
      "Soulver 4" = 1508732804;
      "SponsorBlock" = 1573461917;
      "StopTheMadness Pro" = 6471380298;
      "TestFlight" = 899247664;
      "Things" = 904280696;
      "uBlock Origin Lite" = 6745342698;
      "UnTrap" = 1637438059;
      "WireGuard" = 1451685025;
      "Xcode" = 497799835;
      "Yubico Authenticator" = 1497506650;
    }
    # Remote hosts run nix-darwin's boot-time `services.tailscale` daemon instead of the MAS app.
    // lib.optionalAttrs (!isRemote) {
      "Tailscale" = 1475387142;
    }
    // lib.optionalAttrs (hostName == "daedalus") {
      "Screens 5" = 1663047912;
    };
  };
}
