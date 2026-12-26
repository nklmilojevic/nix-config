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
  version = "2.1.358";
  manifestBaseUrl = "https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases";
  sources = {
    x86_64-linux = {
      platform = "linux-x64";
      hash = "sha256-tIZ0Brv0BT5ifUZqRt3gi1CZYuTwzSQN7vwI7UQGF9U=";
    };
    aarch64-linux = {
      platform = "linux-arm64";
      hash = "sha256-jigpjmifhLj75m8J7PmsreYBpQODor9GMbsz3RwhxAE=";
    };
    x86_64-darwin = {
      platform = "darwin-x64";
      hash = "sha256-7syGrVNy6UIDEVl5i9ajfSZSpX/HUPq96VRp7nIxCHA=";
    };
    aarch64-darwin = {
      platform = "darwin-arm64";
      hash = "sha256-gsCUfiWPKMyFMdbTf7Nn8G8nMcm8BjaKVAOCUMNLjYk=";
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
