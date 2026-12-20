{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  autoPatchelfHook,
  zlib,
  writableTmpDirAsHomeHook,
  versionCheckHook,
  additionalPaths ? [ ],
}:
let
  version = "2.1.353";
  manifestBaseUrl = "https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases";
  sources = {
    x86_64-linux = {
      platform = "linux-x64";
      hash = "sha256-bIu/QfaTYuhKtiv8JhzW0ZHejIwAT+TEqTd05MCN85k=";
    };
    aarch64-linux = {
      platform = "linux-arm64";
      hash = "sha256-wKNRA2/DJa8WWUbqYX+AF2Q4i/okrfIR93j8vO+1t1w=";
    };
    x86_64-darwin = {
      platform = "darwin-x64";
      hash = "sha256-NYT5pxXS3jvc15p3tZPPRAMd83b8oq3ScaG7bB7PqPc=";
    };
    aarch64-darwin = {
      platform = "darwin-arm64";
      hash = "sha256-xLWWXdvFoEjwMOSk/8ev5XLIXeET7K8m8e0dvisSXeU=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "claude-code: unsupported system ${stdenv.hostPlatform.system}");

  additionalOptions = lib.optionalString (
    additionalPaths != [ ]
  ) "--prefix PATH : ${builtins.concatStringsSep ":" additionalPaths}";
in
stdenv.mkDerivation {
  pname = "claude";
  inherit version;

  src = fetchurl {
    url = "${manifestBaseUrl}/${version}/${source.platform}/claude";
    inherit (source) hash;
  };

  nativeBuildInputs = [
    makeWrapper
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];

  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    stdenv.cc.cc.lib
    zlib
  ];

  dontUnpack = true;
  # Preserve the Bun single-file runtime payload.
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 $src $out/bin/claude
    runHook postInstall
  '';

  postFixup = ''
    wrapProgram $out/bin/claude ${additionalOptions} \
      --set DISABLE_AUTOUPDATER 1 \
      --set CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC 1 \
      --set DISABLE_NON_ESSENTIAL_MODEL_CALLS 1 \
      --set DISABLE_TELEMETRY 1
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [
    writableTmpDirAsHomeHook
    versionCheckHook
  ];
  versionCheckKeepEnvironment = [ "HOME" ];
  versionCheckProgramArg = "--version";

  passthru.update = {
    type = "claude-code-manifest";
    versionUrl = "https://registry.npmjs.org/@anthropic-ai/claude-code/latest";
    inherit manifestBaseUrl sources;
  };

  meta = {
    description = "Agentic coding tool that lives in your terminal";
    homepage = "https://claude.ai/code";
    downloadPage = "https://github.com/anthropics/claude-code/releases";
    changelog = "https://github.com/anthropics/claude-code/releases";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames sources;
    mainProgram = "claude";
  };
}
