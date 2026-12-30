{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  autoPatchelfHook,
}:
let
  version = "1.6.6";
  sources = {
    x86_64-linux = {
      platform = "linux_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.6-5246849309868032/linux-x64/cli_linux_x64.tar.gz";
      hash = "sha512-wJS8JvKOX+GAitncaDYssePTuqAt28dDHaha7naiQIh1Vss09BKBDMlThRsy5cuWZwE3ldV0sbz7tjfIn0nJag==";
    };
    aarch64-linux = {
      platform = "linux_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.6-5246849309868032/linux-arm/cli_linux_arm64.tar.gz";
      hash = "sha512-ytvCCpQEPn/X0MVEG9uY+FRRcej5qk9s1oZWJ44S1qmxhTko4m4zQTO9bw7PJaqnRiLy92lg7pLzCMNC5kjpAA==";
    };
    x86_64-darwin = {
      platform = "darwin_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.6-5246849309868032/darwin-x64/cli_mac_x64.tar.gz";
      hash = "sha512-iPX9MvNy7D4t/2hCLhNIty5kVUbGM+U4KNQrJ0Hr3Y5tTRa9jikHkJM3w/Y0Wqm5ba3IQLR5aGf31fKS6eZR6g==";
    };
    aarch64-darwin = {
      platform = "darwin_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.6-5246849309868032/darwin-arm/cli_mac_arm64.tar.gz";
      hash = "sha512-ZkFxo5SXTK0/4GjMe7OziFr+Lk+vO7ZfHzwpa50tdkqYTXY8XXkgrRB+vTCkn5/lh2EiK40NW8nDgxXy62mvTA==";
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
