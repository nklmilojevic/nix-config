{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  version = "0.8.9";
  sources = {
    aarch64-darwin = {
      target = "cp313-cp313-macosx_15_0_universal2";
      hash = "sha256-Ba5ehxusz2hZfybKB9RbmL5qjipF8oT9W2Kq2Pf8Gkc=";
    };
  };
  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "omlx: unsupported system ${stdenvNoCC.hostPlatform.system}");
  wheelName = "omlx-${version}-${source.target}.whl";
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "omlx";
  inherit version;

  src = fetchurl {
    url = "https://github.com/jundot/omlx/releases/download/v${version}/${wheelName}";
    inherit (source) hash;
  };

  dontUnpack = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    install -Dm644 $src $out/${wheelName}
    runHook postInstall
  '';

  passthru = {
    wheel = "${finalAttrs.finalPackage}/${wheelName}";
    pythonVersion = "3.13";
    update = {
      type = "github-release";
      repo = "jundot/omlx";
      asset = "omlx-{version}-{target}.whl";
      inherit sources;
    };
  };

  meta = {
    description = "LLM inference server optimized for Apple Silicon (release wheel)";
    homepage = "https://github.com/jundot/omlx";
    changelog = "https://github.com/jundot/omlx/releases/tag/v${version}";
    license = lib.licenses.asl20;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames sources;
  };
})
