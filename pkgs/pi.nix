{
  lib,
  stdenv,
  fetchurl,
}:
let
  version = "1.12.0";
  sources = {
    x86_64-linux = {
      target = "linux-x64";
      hash = "sha256-mT5Tnvi0mguQ5uor80NSGvHzQJF+S77vZsMLcXEaCWY=";
    };
    aarch64-linux = {
      target = "linux-arm64";
      hash = "sha256-XDwC6/bfeRU7fbqWQrV/QoaOALxkOfQ8JYuAu2rCcLc=";
    };
    x86_64-darwin = {
      target = "darwin-x64";
      hash = "sha256-n4C6ZBp2XbyXJ5OX9BtjXgooiAlPynADHBMoUnVua8s=";
    };
    aarch64-darwin = {
      target = "darwin-arm64";
      hash = "sha256-+/SouvVF0/Agx19pvEpCIsytXDClJsF9VHFtfHBp8gg=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "pi: unsupported system ${stdenv.hostPlatform.system}");

  # The prebuilt napi addons shipped next to the binary are dlopen'd at runtime
  # and need libgcc_s beyond bare glibc.
  runtimeLibraries = [ stdenv.cc.cc.lib ];

  # The aarch64 release binary is linked with 64 KiB segment alignment (every
  # PT_LOAD carries p_align 0x10000); the x86_64 one uses 4 KiB. patchelf
  # assumes 4 KiB unless told otherwise.
  elfPageSize = if stdenv.hostPlatform.isAarch64 then "65536" else "4096";
in
stdenv.mkDerivation {
  pname = "pi";
  inherit version;

  src = fetchurl {
    url = "https://github.com/earendil-works/pi/releases/download/v${version}/pi-${source.target}.tar.gz";
    inherit (source) hash;
  };

  sourceRoot = "pi";

  # The release artifact is a Bun single-file executable: stripping breaks
  # the appended JS bundle / compressed assets and voids the macOS signature.
  dontStrip = true;
  # All ELF rewriting happens in postFixup with an explicit page size.
  dontPatchELF = true;

  # pi resolves its theme/, docs/, examples/, export-html/, native/ and
  # node_modules/ trees relative to the executable, so keep the whole tree
  # together and expose only a symlink on PATH.
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/libexec" "$out/bin"
    cp -R . "$out/libexec/pi"
    chmod -R u+w "$out/libexec/pi"
    chmod +x "$out/libexec/pi/pi"
    ln -s "$out/libexec/pi/pi" "$out/bin/pi"
    runHook postInstall
  '';

  # Only rewrite the interpreter on the Bun single-file binary; napi addons are
  # ordinary shared objects and take a normal rpath.
  postFixup = lib.optionalString stdenv.hostPlatform.isLinux ''
    patchelf \
      --page-size ${elfPageSize} \
      --set-interpreter "$(cat "$NIX_CC/nix-support/dynamic-linker")" \
      "$out/libexec/pi/pi"

    find "$out/libexec/pi" -name '*.node' -type f -print0 | while IFS= read -r -d "" addon; do
      patchelf --set-rpath "${lib.makeLibraryPath runtimeLibraries}" "$addon"
    done
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR"
    export PI_OFFLINE=1
    $out/bin/pi --version | grep -q "${version}"
    $out/bin/pi --help | grep -q "pi - AI coding assistant"
    runHook postInstallCheck
  '';

  passthru.update = {
    type = "github-release";
    repo = "earendil-works/pi";
    asset = "pi-{target}.tar.gz";
    inherit sources;
  };

  meta = {
    description = "Coding agent CLI with read, bash, edit and write tools and session management";
    homepage = "https://pi.dev";
    changelog = "https://github.com/earendil-works/pi/releases/tag/v${version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames sources;
    mainProgram = "pi";
  };
}
