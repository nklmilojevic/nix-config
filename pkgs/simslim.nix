{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  version = "0.15.0";
  sources = {
    aarch64-darwin = {
      target = "macos-arm64";
      hash = "sha256-jbLXucQffLySXIg6KQeilB6Li/jW/IzEznNDqDDWGjE=";
    };
  };
  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "simslim: unsupported system ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "simslim";
  inherit version;

  src = fetchurl {
    url = "https://github.com/MobAI-App/simslim/releases/download/v${version}/simslim-v${version}-${source.target}.tar.gz";
    inherit (source) hash;
  };

  sourceRoot = ".";
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 simslim $out/bin/simslim
    runHook postInstall
  '';

  meta = {
    description = "Run more iOS simulators on one Mac by disabling unneeded background daemons";
    homepage = "https://github.com/MobAI-App/simslim";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "simslim";
  };
}
