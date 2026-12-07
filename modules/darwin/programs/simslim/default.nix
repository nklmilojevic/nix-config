{
  config,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs) baguette simslim;
  logDir = "${config.home.homeDirectory}/Library/Logs/simslim";
in
lib.mkIf (hostName == "knossos") {
  home.packages = [
    baguette
    simslim
  ];

  # launchd does not create the parent directory of StandardOutPath.
  home.activation.simslimLogDir = lib.hm.dag.entryBefore [ "setupLaunchAgents" ] ''
    run mkdir -p ${logDir}
  '';

  # Keep simulators slim automatically before and during boot, including
  # simulators started headlessly by baguette or cloned by xcodebuild.
  launchd.agents.simslim-watch = {
    enable = true;
    config = {
      Label = "com.mobai-app.simslim.watch";
      ProgramArguments = [
        "${simslim}/bin/simslim"
        "watch"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "${logDir}/out.log";
      StandardErrorPath = "${logDir}/err.log";
      ThrottleInterval = 5;
    };
  };
}
