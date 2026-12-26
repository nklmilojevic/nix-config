{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  version = "0.6.2";
  sources = {
    aarch64-darwin = {
      target = "macOS_arm64";
      hash = "sha256-UHOVgMFiv9abWMo9a2B1qvKo3x81UkG4fOnq/RtzAyk=";
    };
  };
  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "baguette: unsupported system ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "baguette";
  inherit version;

  src = fetchurl {
    url = "https://github.com/tddworks/baguette/releases/download/v${version}/baguette_v${version}_${source.target}.tar.gz";
    inherit (source) hash;
  };

  dontStrip = true;

  # Binary, Swift compatibility dylib (@loader_path), and SPM resource bundle
  # must sit side-by-side at runtime; install into libexec and symlink into bin.
  installPhase = ''
    runHook preInstall
    mkdir -p $out/libexec/baguette $out/bin
    install -Dm755 Baguette $out/libexec/baguette/baguette
    install -Dm755 libswiftCompatibilitySpan.dylib $out/libexec/baguette/libswiftCompatibilitySpan.dylib
    cp -R Baguette_Baguette.bundle $out/libexec/baguette/
    ln -s ../libexec/baguette/baguette $out/bin/baguette
    runHook postInstall
  '';

  passthru.update = {
    type = "github-release";
    repo = "tddworks/baguette";
    asset = "baguette_v{version}_{target}.tar.gz";
    inherit sources;
  };

  meta = {
    description = "Headless control for iOS simulators, real iPhones, and Android emulators";
    homepage = "https://github.com/tddworks/baguette";
    license = lib.licenses.asl20;
    platforms = builtins.attrNames sources;
    mainProgram = "baguette";
  };
}
