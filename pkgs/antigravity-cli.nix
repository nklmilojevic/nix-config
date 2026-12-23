{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  autoPatchelfHook,
}:
let
  version = "1.6.3";
  sources = {
    x86_64-linux = {
      platform = "linux_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.3-6436761342181376/linux-x64/cli_linux_x64.tar.gz";
      hash = "sha512-9UAH73qq/qNlNUWXgMRFD4a/N8QCUDqH2IA2NkVADqtj/aGfzy3rVeRRu/kBlo7OFZDmSKkeQ746wHIxTOEQTw==";
    };
    aarch64-linux = {
      platform = "linux_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.3-6436761342181376/linux-arm/cli_linux_arm64.tar.gz";
      hash = "sha512-Lfq6si0IH5TZtqv93SoG3Cr6y9ZPwTiJ0Sj2RMHNwXQttRA1HDiSWhLR9dosfJurXOiPk432JRfYIF5OJbdBpg==";
    };
    x86_64-darwin = {
      platform = "darwin_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.3-6436761342181376/darwin-x64/cli_mac_x64.tar.gz";
      hash = "sha512-3fORqIbgIe/82+7p6rruRlDHbGIRpCx7ADFZagT+NnCbNLimJpdOK0yDKFG2+SuNarRIen7uuJa91b9fR43UsQ==";
    };
    aarch64-darwin = {
      platform = "darwin_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.3-6436761342181376/darwin-arm/cli_mac_arm64.tar.gz";
      hash = "sha512-cVopnhe2iuYjHjP1dZzJbY+WKUvuFLJ3TWJVnkKpfmXLlmO/iut59Qqq3wJ3/BoBOnUKGA+PvkLmB7zyL2XnjQ==";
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
