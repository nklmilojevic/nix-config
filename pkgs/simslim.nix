{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  version = "0.18.0";
  sources = {
    aarch64-darwin = {
      target = "macos-arm64";
      hash = "sha256-0WHOk4lFI5u6rqdnlpxWI1z/TtdgXA1gMkomRiY8ACA=";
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

  passthru.update = {
    type = "github-release";
    repo = "MobAI-App/simslim";
    asset = "simslim-v{version}-{target}.tar.gz";
    inherit sources;
  };

  meta = {
    description = "Run more iOS simulators on one Mac by disabling unneeded background daemons";
    homepage = "https://github.com/MobAI-App/simslim";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "simslim";
  };
}
