{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  autoPatchelfHook,
}:
let
  version = "1.6.4";
  sources = {
    x86_64-linux = {
      platform = "linux_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.4-4620199824064512/linux-x64/cli_linux_x64.tar.gz";
      hash = "sha512-7FhEwxMM14uczbEOyb9vbslgkztMw+/nwjxqgLRjVZHSpLPMnY4lxa/gtgrd3KNFLL6mcRK63kLwkkCtXh0ycg==";
    };
    aarch64-linux = {
      platform = "linux_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.4-4620199824064512/linux-arm/cli_linux_arm64.tar.gz";
      hash = "sha512-TMymTdfriq/MBRM1D01/O0bHHCpxdR7KMpoMSStMWf5ifZ50F4bcug+wLHAUN0c5LrE4BXPOBilpCGiv7kCSZQ==";
    };
    x86_64-darwin = {
      platform = "darwin_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.4-4620199824064512/darwin-x64/cli_mac_x64.tar.gz";
      hash = "sha512-ci7vLLEQwxHtoOoWHMhyNNh1kfUsOvPIf08cZAcf1MvPJzrE9GcPBtLxffwt+qSTwOzPO2ctWOl0U9pO3caNPg==";
    };
    aarch64-darwin = {
      platform = "darwin_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.4-4620199824064512/darwin-arm/cli_mac_arm64.tar.gz";
      hash = "sha512-4lD9+7cgNJnmbxUWZoN4pCaVzkUAgIz8K+1XFXnA9WfWb9eRjGB4ICFoVkLPSsHMs3H4eF5bPGm26pe2tDwx6Q==";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "antigravity-cli: unsupported system ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "antigravity-cli";
  inherit version;

  src = fetchurl {
    inherit (source) url hash;
  };

  sourceRoot = ".";

  nativeBuildInputs = [
    makeWrapper
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 antigravity $out/libexec/antigravity-cli/agy
    makeWrapper $out/libexec/antigravity-cli/agy $out/bin/agy \
      --set AGY_CLI_DISABLE_AUTO_UPDATE 1
    runHook postInstall
  '';

  passthru.update = {
    type = "antigravity-manifest";
    manifestBaseUrl = "https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests";
    inherit sources;
  };

  meta = {
    description = "Google Antigravity command-line interface";
    homepage = "https://antigravity.google";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames sources;
    mainProgram = "agy";
  };
}
