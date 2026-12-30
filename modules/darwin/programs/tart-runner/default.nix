{
  config,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  homeDir = config.home.homeDirectory;
  logDir = "${homeDir}/Library/Logs/tart-runner";
  configFile = "${config.xdg.configHome}/tart-runner/config.toml";
  python = pkgs.python3;
  runnerScript = ./runner.py;
  bakeScript = ./bake-golden.sh;
in
lib.mkIf (hostName == "knossos") {
  xdg.configFile."tart-runner/config.toml".text = ''
    tart_home = "/Volumes/ci/tart"
    golden = "knossos-macos-26"
    tart_bin = "/opt/homebrew/bin/tart"
    ssh_user = "admin"
    ssh_key = "${homeDir}/.ssh/tart-runner-ed25519"
    keychain_service = "knossos-tart-runner"
    keychain_account = "github-token"
    poll_seconds = 20
    max_concurrent = 2
    vm_cpus = 6
    vm_memory_mb = 10240
    job_timeout_seconds = 10800

    # katamaran and sofka carry their old label next to home-arm64 until their workflows
    # have switched to it.
    [[repos]]
    name = "nklmilojevic/katamaran"
    labels = ["self-hosted", "macOS", "ARM64", "home-arm64", "knossos-release"]
    allow_events = ["release", "workflow_dispatch"]

    [[repos]]
    name = "nklmilojevic/thurm"
    labels = ["self-hosted", "macOS", "ARM64", "home-arm64"]
    allow_events = ["release", "workflow_dispatch", "schedule", "push", "pull_request"]

    [[repos]]
    name = "nklmilojevic/kasetofon"
    labels = ["self-hosted", "macOS", "ARM64", "home-arm64"]
    allow_events = ["release", "workflow_dispatch", "push", "pull_request"]

    [[repos]]
    name = "nklmilojevic/sofka"
    labels = ["self-hosted", "macOS", "ARM64", "home-arm64", "knossos-mac"]
    allow_events = ["release", "workflow_dispatch", "push", "pull_request"]

    [[repos]]
    name = "nklmilojevic/thurm-ios"
    labels = ["self-hosted", "macOS", "ARM64", "knossos-mac"]
    allow_events = ["release", "workflow_dispatch", "push", "pull_request"]
    skip_actors = ["renovate[bot]", "dependabot[bot]"]
  '';

  home.file.".local/bin/tart-runner-bake" = {
    executable = true;
    source = bakeScript;
  };

  # launchd does not create the parent directory of StandardOutPath.
  home.activation.tartRunnerLogDir = lib.hm.dag.entryBefore [ "setupLaunchAgents" ] ''
    run mkdir -p ${lib.escapeShellArg logDir}
  '';

  launchd.agents.tart-runner = {
    enable = true;
    config = {
      Label = "dev.knossos.tart-runner";
      ProgramArguments = [
        "${python}/bin/python3"
        "${runnerScript}"
        configFile
      ];
      EnvironmentVariables = {
        PATH = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
        TART_HOME = "/Volumes/ci/tart";
        PYTHONUNBUFFERED = "1";
      };
      RunAtLoad = true;
      KeepAlive = true;
      ExitTimeOut = 60;
      ThrottleInterval = 30;
      WorkingDirectory = homeDir;
      StandardOutPath = "${logDir}/runner.log";
      StandardErrorPath = "${logDir}/runner.log";
    };
  };
}
