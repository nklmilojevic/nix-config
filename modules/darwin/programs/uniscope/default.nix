# uniscope: read-only UniFi snapshots and events, collected on a schedule.
# The API key lives in the login Keychain (service `unifly`, account
# `default/api-key`), never here.
{
  config,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs) uniscope;
  logDir = "${config.home.homeDirectory}/Library/Logs/uniscope";
  skill = "${uniscope}/share/uniscope/skills/uniscope";
  collect = mode: schedule: {
    enable = true;
    config = {
      Label = "io.github.igrigorik.uniscope.${mode}";
      ProgramArguments = [
        "${uniscope}/bin/uniscope"
        "collect"
        "--${mode}"
      ];
      StandardOutPath = "${logDir}/${mode}.log";
      StandardErrorPath = "${logDir}/${mode}.log";
    }
    // schedule;
  };
in
lib.mkIf (hostName == "knossos") {
  home.packages = [ uniscope ];

  home.file = {
    ".config/uniscope/config.toml".text = ''
      [controller]
      url = "https://10.5.0.1"
      tls_insecure = true
    '';
    ".agents/skills/uniscope".source = skill;
    ".claude/skills/uniscope".source = skill;
  };

  # launchd does not create the parent directory of StandardOutPath.
  home.activation.uniscopeLogDir = lib.hm.dag.entryBefore [ "setupLaunchAgents" ] ''
    run mkdir -p ${logDir}
  '';

  launchd.agents = {
    uniscope-snapshot = collect "snapshot" { StartCalendarInterval = [ { Minute = 0; } ]; };
    uniscope-events = collect "events" { StartInterval = 900; };
  };
}
