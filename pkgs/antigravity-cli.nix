{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  autoPatchelfHook,
}:
let
  version = "1.6.1";
  sources = {
    x86_64-linux = {
      platform = "linux_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.1-5833254750781440/linux-x64/cli_linux_x64.tar.gz";
      hash = "sha512-MLn0a401dPayZOpFmdmO8CbjK0bgvLFgUiHY4nlpaK33q15fr+/ec3Gbyl/DzEgf3CcWBh0EY8dpYVM+PrzywA==";
    };
    aarch64-linux = {
      platform = "linux_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.1-5833254750781440/linux-arm/cli_linux_arm64.tar.gz";
      hash = "sha512-KFthBRrNHW/0XK+Dfn7IyWf9Geuq4/n0l/HhUY2Qx+7Qz/WaXSENWfUkiGVYaOQF9P70zT2cmQjNcojt91zUdA==";
    };
    x86_64-darwin = {
      platform = "darwin_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.1-5833254750781440/darwin-x64/cli_mac_x64.tar.gz";
      hash = "sha512-nBZ56ci+4XWhv+oBGzHfFiHjB4qfYOXUuDoGX2SvgPCGF7nUDZjVBXSo0JNFtsHLLM9ipfKSygCThsqNfLchXg==";
    };
    aarch64-darwin = {
      platform = "darwin_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.1-5833254750781440/darwin-arm/cli_mac_arm64.tar.gz";
      hash = "sha512-1SDzuCmGIT82sFIgzm/Uskm01BpaxrGN49uBYx15u7bPmWVQ6+dOfEbGOOEengGjrwWp2Vw3XfS+lWqsTJYeeA==";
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
