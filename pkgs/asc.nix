{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
}:
let
  version = "7.22.1";
  sources = {
    x86_64-linux = {
      target = "linux_amd64";
      hash = "sha256-MjlqJWTwcwi14BpzOOKmR7z2iFEl3PkQEh6H2Ae4hZM=";
    };
    aarch64-linux = {
      target = "linux_arm64";
      hash = "sha256-5NkMkFlrRtq4TtBjqeh1nAVsEm7A1oCRcDnWXL8gLlk=";
    };
    x86_64-darwin = {
      target = "macOS_amd64";
      hash = "sha256-fleFwiAdDyWQEoZAKGtOT9g4x/AZdG7sqAdTM+NR3zE=";
    };
    aarch64-darwin = {
      target = "macOS_arm64";
      hash = "sha256-uKoBBA22ikhWEM7ow9Vej6cxx1kBJCR90nAgTwdJ3T8=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "asc: unsupported system ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "asc";
  inherit version;

  src = fetchurl {
    url = "https://github.com/rorkai/App-Store-Connect-CLI/releases/download/${version}/asc_${version}_${source.target}";
    inherit (source) hash;
  };

  nativeBuildInputs = [ makeWrapper ];

  dontUnpack = true;
  # The Linux artifacts are static Go binaries and the macOS ones link only
  # system frameworks; keeping them byte-identical also preserves the Developer
  # ID signature on the Mach-O builds.
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 $src $out/libexec/asc/asc
    makeWrapper $out/libexec/asc/asc $out/bin/asc \
      --set ASC_TELEMETRY_DISABLED 1
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    HOME="$TMPDIR" $out/bin/asc --version | grep -q "${version}"
    runHook postInstallCheck
  '';

  passthru.update = {
    type = "github-release";
    repo = "rorkai/App-Store-Connect-CLI";
    tagPrefix = "";
    asset = "asc_{version}_{target}";
    inherit sources;
  };

  meta = {
    description = "Unofficial CLI for App Store Connect";
    homepage = "https://asccli.sh";
    changelog = "https://github.com/rorkai/App-Store-Connect-CLI/releases/tag/${version}";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames sources;
    mainProgram = "asc";
  };
}
