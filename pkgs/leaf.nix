{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  alsa-lib,
  fontconfig,
}:
let
  version = "0.22.2";
  # Official release tarballs include the macOS Xcode 26 / iOS Simulator native
  # helpers (WebKit browser, Simulator, 3D model viewer, audio captions, Duo
  # hinge) that build.rs cannot compile inside a Nix sandbox.
  sources = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-dOdZl+Exg6YJ0BALUxu6Dcghk4qwkqzMxqpwJQuFEpY=";
    };
    x86_64-linux = {
      target = "x86_64-unknown-linux-gnu";
      hash = "sha256-9v84NgBzjIGg7GHGMIES6yeD8Hw6b8AYX11ixhDFaSo=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-gnu";
      hash = "sha256-j/nKOYW/w6HeiBwpoyby+jrcnqdoeNAGTaHx3rAP4Wc=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "leaf: unsupported system ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "leaf";
  inherit version;

  src = fetchurl {
    url = "https://github.com/DeepanshuMishraa/leaf/releases/download/v${version}/leaf-${source.target}.tar.gz";
    inherit (source) hash;
  };

  sourceRoot = ".";
  dontStrip = true;

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    alsa-lib
    stdenv.cc.cc.lib
  ];
  # font-kit and fontique dlopen libfontconfig.so.1 at runtime on Linux.
  runtimeDependencies = lib.optionals stdenv.hostPlatform.isLinux [
    (lib.getLib fontconfig)
  ];

  installPhase = ''
    runHook preInstall
    install -Dm755 leaf $out/bin/leaf
    install -Dm644 LICENSE $out/share/doc/leaf/LICENSE
    install -Dm644 LICENSE.assimp $out/share/doc/leaf/LICENSE.assimp
    runHook postInstall
  '';

  passthru.update = {
    type = "github-release";
    repo = "DeepanshuMishraa/leaf";
    asset = "leaf-{target}.tar.gz";
    inherit sources;
  };

  meta = {
    description = "Read PDFs, markdown files and web articles in the terminal, and review diffs";
    homepage = "https://github.com/DeepanshuMishraa/leaf";
    license = [
      lib.licenses.mit
      lib.licenses.bsd3
    ];
    platforms = builtins.attrNames sources;
    mainProgram = "leaf";
  };
}
