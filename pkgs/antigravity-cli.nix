{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  autoPatchelfHook,
}:
let
  version = "1.6.5";
  sources = {
    x86_64-linux = {
      platform = "linux_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.5-6320729260687360/linux-x64/cli_linux_x64.tar.gz";
      hash = "sha512-O5dJ+4PhsQsiqhaESUZ9QXshah2sWV1XRFP4bH+AIsRgBDgfnVv4iYtE3Vu8bLrMmrw8SzONvK+wL0li82ux+A==";
    };
    aarch64-linux = {
      platform = "linux_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.5-6320729260687360/linux-arm/cli_linux_arm64.tar.gz";
      hash = "sha512-6RMyYv8CskdInspoPZEjNAM4dcyG5ZMA/Koje4RpbXtm3jRaaavewB+hWn/Uh2q71NhzR/BqgSj/iR6JxmSYTg==";
    };
    x86_64-darwin = {
      platform = "darwin_amd64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.5-6320729260687360/darwin-x64/cli_mac_x64.tar.gz";
      hash = "sha512-hMU5vkvyy0AyzRtb4NiCTCTfKVGs5GQpWM4Zc6Uhz4PlZtlx1gHct1QHFd4ho/AOsefwMANRyZlzz4Dz0fmlrQ==";
    };
    aarch64-darwin = {
      platform = "darwin_arm64";
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.5-6320729260687360/darwin-arm/cli_mac_arm64.tar.gz";
      hash = "sha512-+Nbqj+mkvJxA2sDYjdZ41FZ6JwGLclQoJ9K2/QC+R3E2gPPbdYPbGruhNXdxRZkfbrlU72YXXB9xXvTnZNWqfA==";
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
