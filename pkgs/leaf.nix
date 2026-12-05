{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  alsa-lib,
  fontconfig,
}:
let
  version = "0.20.3";
  # Official release tarballs include the macOS Xcode 26 / iOS Simulator native
  # helpers (WebKit browser, Simulator, 3D model viewer, audio captions, Duo
  # hinge) that build.rs cannot compile inside a Nix sandbox.
  sources = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-h0OpuWw5eMRLKvonY/u+fBOZy1vhx56ZlWfhGR6pbtY=";
    };
    x86_64-linux = {
      target = "x86_64-unknown-linux-gnu";
      hash = "sha256-xqyjczTK1WkiaKxoqvFB0MZyR5zp2HUyRslv/vJGjXk=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-gnu";
      hash = "sha256-E2BIGNPLtJglwKTPgu8FcoRThOk4933xe5AvCzDj1gA=";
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
