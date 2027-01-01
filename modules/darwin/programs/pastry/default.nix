{
  config,
  hostName,
  lib,
  pkgs,
  ...
}:
let
  homeDir = config.home.homeDirectory;
  ciDir = "${homeDir}/ci";
  logDir = "${homeDir}/Library/Logs/pastry";
  stateDir = "${homeDir}/.local/state/pastry";
  configFile = "${config.xdg.configHome}/pastry/config.toml";
in
lib.mkIf (hostName == "knossos") {
  home.packages = [ pkgs.pastry ];

  xdg.configFile."pastry/config.toml".text = ''
    tart_home = "${ciDir}/tart"
    tart_bin = "/opt/homebrew/bin/tart"
    state_dir = "${stateDir}"
    control_socket = "${stateDir}/pastry.sock"
    vm_prefix = "knossos-runner-"
    poll_seconds = 20
    max_concurrent = 2
    job_timeout_seconds = 10800

    [auth]
    mode = "pat"
    keychain_service = "knossos-tart-runner"
    keychain_account = "github-token"

    [cache]
    enabled = true
    root = "${ciDir}/pastry-cache"
    max_repo_gb = 10
    max_total_gb = 30
    max_age_days = 7
    default_branch_mode = "cow"

    [router]
    enabled = false

    [profiles.macos-26]
    os = "macos"
    arch = "arm64"
    base_image = "ghcr.io/cirruslabs/macos-tahoe-xcode:latest"
    golden = "knossos-macos-26"
    cpus = 6
    memory_mb = 10240
    ssh_user = "admin"
    ssh_key = "${homeDir}/.ssh/tart-runner-ed25519"
    runner_version = "2.339.1"
    runner_sha256 = "7858ee3f0b31047857e4d2a5ab1858ac57dc585152033cc3c806434376826962"
    warm_standby = 0
    warm_mode = "preclone"
    fallback_runner = "macos-15"

    [[repos]]
    name = "nklmilojevic/katamaran"
    profile = "macos-26"
    default_branch = "main"
    labels = ["self-hosted", "macOS", "ARM64", "home-arm64"]
    allow_events = ["release", "workflow_dispatch", "pull_request"]
    cache_enabled = true

    [[repos]]
    name = "nklmilojevic/thurm"
    profile = "macos-26"
    default_branch = "main"
    labels = ["self-hosted", "macOS", "ARM64", "home-arm64"]
    allow_events = ["release", "workflow_dispatch", "schedule", "push", "pull_request"]
    cache_enabled = true

    [[repos]]
    name = "nklmilojevic/kasetofon"
    profile = "macos-26"
    default_branch = "main"
    labels = ["self-hosted", "macOS", "ARM64", "home-arm64"]
    allow_events = ["release", "workflow_dispatch", "push", "pull_request"]
    cache_enabled = true

    [[repos]]
    name = "nklmilojevic/sofka"
    profile = "macos-26"
    default_branch = "main"
    labels = ["self-hosted", "macOS", "ARM64", "home-arm64"]
    allow_events = ["release", "workflow_dispatch", "push", "pull_request"]
    cache_enabled = true

    [[repos]]
    name = "nklmilojevic/thurm-ios"
    profile = "macos-26"
    default_branch = "main"
    labels = ["self-hosted", "macOS", "ARM64", "knossos-mac"]
    allow_events = ["release", "workflow_dispatch", "push", "pull_request"]
    skip_actors = ["renovate[bot]", "dependabot[bot]"]
    cache_enabled = true
  '';

  home.activation.pastryLogDir = lib.hm.dag.entryBefore [ "setupLaunchAgents" ] ''
    run mkdir -p ${lib.escapeShellArg logDir}
  '';

  launchd.agents.pastry = {
    enable = true;
    config = {
      Label = "dev.knossos.pastry";
      ProgramArguments = [
        "${pkgs.pastry}/bin/pastry"
        "run"
        "--config"
        configFile
      ];
      EnvironmentVariables = {
        PATH = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
        TART_HOME = "${ciDir}/tart";
      };
      RunAtLoad = true;
      KeepAlive = true;
      ExitTimeOut = 120;
      ThrottleInterval = 30;
      WorkingDirectory = homeDir;
      StandardOutPath = "${logDir}/pastry.log";
      StandardErrorPath = "${logDir}/pastry.log";
    };
  };
}
