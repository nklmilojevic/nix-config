{
  lib,
  stdenv,
  fetchurl,
  symlinkJoin,
  writeShellScript,
  gnugrep,
}:
let
  version = "1.26.0";
  sources = {
    aarch64-linux = {
      target = "linux-arm64";
      hash = "sha256-ME9RgoupQcA9JO+nfEpLz/CZgje6Z6gZ8nmWwy1VUc0=";
    };
    x86_64-linux = {
      target = "linux-x64";
      hash = "sha256-iAC8R6FLfkNyKV/weblD7nPF/5XaSL4bCK/cubbOugM=";
    };
    x86_64-darwin = {
      target = "macos-x64";
      hash = "sha256-mtSCn8ltJLAhiIeYCSSLATSIOf78RGmIVyKHFNoWTQU=";
    };
    aarch64-darwin = {
      target = "macos-arm64";
      hash = "sha256-dvZoxHdvdIGzVFz2sUiubwZDp1ovVMEt/MIBdeDA6Ek=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "varlock: unsupported system ${stdenv.hostPlatform.system}");

  unwrapped = stdenv.mkDerivation {
    pname = "varlock";
    inherit version;

    src = fetchurl {
      url = "https://github.com/dmno-dev/varlock/releases/download/varlock%40${version}/varlock-${source.target}.tar.gz";
      inherit (source) hash;
    };

    sourceRoot = ".";

    # The varlock binary locates its local-encryption helper relative to itself:
    # varlock-local-encrypt on Linux, VarlockEnclave.app on macOS.
    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin
      install -m755 varlock $out/bin/varlock
      ${lib.optionalString stdenv.hostPlatform.isLinux ''
        install -m755 varlock-local-encrypt $out/bin/varlock-local-encrypt
      ''}
      ${lib.optionalString stdenv.hostPlatform.isDarwin ''
        cp -R VarlockEnclave.app $out/bin/VarlockEnclave.app
      ''}
      runHook postInstall
    '';

    meta = {
      description = "AI-safe .env files: schemas, validation, secrets, and redaction";
      homepage = "https://varlock.dev";
      license = lib.licenses.mit;
      platforms = builtins.attrNames sources;
      mainProgram = "varlock";
    };
  };

  # Runs varlock through sefko when sefko is on PATH and supports --if-trusted,
  # so trusted projects read secrets from memory instead of prompting 1Password.
  real = lib.escapeShellArg "${unwrapped}/bin/varlock";
  wrapper = writeShellScript "varlock" ''
    if command -v sefko >/dev/null 2>&1 && sefko exec --help 2>/dev/null | ${lib.getExe gnugrep} -q -- --if-trusted; then
      exec sefko exec --if-trusted -- ${real} "$@"
    fi
    exec ${real} "$@"
  '';
in
symlinkJoin {
  pname = "varlock";
  inherit version;
  paths = [ unwrapped ];
  postBuild = ''
    rm "$out/bin/varlock"
    ln -s ${wrapper} "$out/bin/varlock"
  '';
  passthru = {
    inherit unwrapped;
    update = {
      type = "github-release";
      repo = "dmno-dev/varlock";
      tagPrefix = "varlock@";
      asset = "varlock-{target}.tar.gz";
      inherit sources;
    };
  };
  meta = unwrapped.meta // {
    description = "varlock, run through sefko when it is installed";
    mainProgram = "varlock";
  };
}
