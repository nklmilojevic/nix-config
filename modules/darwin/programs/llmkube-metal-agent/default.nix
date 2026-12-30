{
  config,
  hostName,
  isRemote,
  lib,
  ...
}:
let
  homeDir = config.home.homeDirectory;
  stateDir = "${homeDir}/Library/Application Support/llmkube/metal-agent";
  logDir = "${homeDir}/Library/Logs/llmkube";
in
lib.mkIf isRemote {
  home.activation.llmkubeLogDir = lib.hm.dag.entryBefore [ "setupLaunchAgents" ] ''
    run mkdir -p ${lib.escapeShellArg logDir}
  '';

  launchd.agents.llmkube-metal-agent = {
    enable = true;
    config = {
      Label = "com.llmkube.metal-agent";
      ProgramArguments = [
        "/opt/homebrew/bin/llmkube-metal-agent"
        "--kubeconfig"
        "${stateDir}/kubeconfig"
        "--namespace"
        "ai"
        "--metal-node"
        hostName
        "--renew-service-account-token"
        "--log-level"
        "info"
        "--llama-server"
        "/opt/homebrew/bin/llama-server"
        "--omlx-bin"
        "/var/empty/omlx-is-managed-by-launchd"
        "--allowed-model-roots"
        "${homeDir}/dev/var/omlx/models"
        "--allow-model-memory-budget-override"
      ];
      AssociatedBundleIdentifiers = "dev.llmkube.metal-agent";
      EnvironmentVariables = {
        GGML_METAL_ENABLE = "1";
        PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin";
      };
      KeepAlive.SuccessfulExit = false;
      Nice = -5;
      RunAtLoad = true;
      ThrottleInterval = 30;
      WorkingDirectory = homeDir;
      StandardOutPath = "${logDir}/metal-agent.log";
      StandardErrorPath = "${logDir}/metal-agent.log";
    };
  };
}
