{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  version = "1.0.0";
  sources = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-0Kw2oBHCk4Gr1ZIXicHGdypv5LXNMGRs1J4X/abubHk=";
    };
  };
  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "uniscope: unsupported system ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "uniscope";
  inherit version;

  src = fetchurl {
    url = "https://github.com/igrigorik/uniscope/releases/download/v${version}/uniscope-v${version}-${source.target}.tar.gz";
    inherit (source) hash;
  };

  # Keep the upstream signature: the macOS Local Network permission follows
  # its fixed identifier across upgrades.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 uniscope $out/bin/uniscope
    mkdir -p $out/share/uniscope
    cp -R skills $out/share/uniscope/
    runHook postInstall
  '';

  passthru.update = {
    type = "github-release";
    repo = "igrigorik/uniscope";
    asset = "uniscope-v{version}-{target}.tar.gz";
    inherit sources;
  };

  meta = {
    description = "Read-only, evidence-backed feedback loop for UniFi networks";
    homepage = "https://github.com/igrigorik/uniscope";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "uniscope";
  };
}
