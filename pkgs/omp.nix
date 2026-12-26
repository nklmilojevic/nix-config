{
  lib,
  stdenv,
  fetchurl,
  installShellFiles,
  makeBinaryWrapper,
  alsa-lib,
  libopus,
  libpulseaudio,
}:
let
  version = "19.8.14";
  sources = {
    x86_64-linux = {
      target = "linux-x64";
      hash = "sha256-kTg8rJvuYP9cTIQ0pBIXZoKMSx4mOcXvTgqFY3xqclo=";
    };
    aarch64-linux = {
      target = "linux-arm64";
      hash = "sha256-RD0pVASiA3VjU0MxDI10qh7blfgH4Qtw/yZBbaSKJDI=";
    };
    x86_64-darwin = {
      target = "darwin-x64";
      hash = "sha256-DBSOLeIU8EzzOW4gLvO6Qcg7NIeWzpdqyW0HiZ1xw4U=";
    };
    aarch64-darwin = {
      target = "darwin-arm64";
      hash = "sha256-R8KvRgVouMq4kurgmOdYAESzgReP9ee/YXbhriZ53I0=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "omp: unsupported system ${stdenv.hostPlatform.system}");

  # Prebuilt addons omp extracts and dlopen's at runtime resolve these by
  # soname. The agent injects OMP_NATIVE_LIBRARY_PATH into its inference worker
  # subprocesses' LD_LIBRARY_PATH instead of exporting it process-wide.
  runtimeLibraries = [
    stdenv.cc.cc.lib
    alsa-lib
    libopus
    libpulseaudio
  ];

  # The aarch64 release binary is linked with 64 KiB segment alignment (every
  # PT_LOAD carries p_align 0x10000); the x86_64 one uses 4 KiB. patchelf
  # assumes 4 KiB unless told otherwise.
  elfPageSize = if stdenv.hostPlatform.isAarch64 then "65536" else "4096";
in
stdenv.mkDerivation {
  pname = "omp";
  inherit version;

  src = fetchurl {
    url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/omp-${source.target}";
    inherit (source) hash;
  };

  nativeBuildInputs = [
    installShellFiles
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ makeBinaryWrapper ];

  dontUnpack = true;
  # The release artifact is a Bun single-file executable: stripping breaks
  # the appended JS bundle / compressed native addon and voids the macOS
  # signature.
  dontStrip = true;
  # All ELF rewriting happens in postFixup with an explicit page size.
  dontPatchELF = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 $src $out/bin/omp
    runHook postInstall
  '';

  # Only the interpreter may be rewritten. Growing the dynamic section of this
  # Bun single-file executable shifts the appended payload and makes the aarch64
  # binary SIGSEGV before main, so runtime addons use OMP_NATIVE_LIBRARY_PATH.
  postFixup =
    lib.optionalString stdenv.hostPlatform.isLinux ''
      patchelf \
        --page-size ${elfPageSize} \
        --set-interpreter "$(cat "$NIX_CC/nix-support/dynamic-linker")" \
        "$out/bin/omp"
      wrapProgram "$out/bin/omp" \
        --set-default OMP_NATIVE_LIBRARY_PATH "${lib.makeLibraryPath runtimeLibraries}"
    ''
    + lib.optionalString (stdenv.buildPlatform.canExecute stdenv.hostPlatform) ''
      export HOME="$TMPDIR"
      for shell in bash zsh fish; do
        $out/bin/omp completions "$shell" > "$TMPDIR/omp.$shell"
      done
      installShellCompletion --cmd omp \
        --bash "$TMPDIR/omp.bash" \
        --zsh "$TMPDIR/omp.zsh" \
        --fish "$TMPDIR/omp.fish"
    '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    HOME="$TMPDIR" $out/bin/omp --version | grep -q "${version}"
    HOME="$TMPDIR" $out/bin/omp --smoke-test | grep -q "smoke-test: ok"
    runHook postInstallCheck
  '';

  passthru.update = {
    type = "github-release";
    repo = "can1357/oh-my-pi";
    asset = "omp-{target}";
    inherit sources;
  };

  meta = {
    description = "Terminal-based coding agent with multi-model support";
    homepage = "https://omp.sh";
    changelog = "https://github.com/can1357/oh-my-pi/releases/tag/v${version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames sources;
    mainProgram = "omp";
  };
}
