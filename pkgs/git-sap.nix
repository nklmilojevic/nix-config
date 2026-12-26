{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchurl,
}:
let
  bloodVersion = "0.0.23";
  blood = stdenv.mkDerivation {
    pname = "blood";
    version = bloodVersion;

    src = fetchurl {
      url = "https://github.com/anomalyco/blood/releases/download/v${bloodVersion}/blood-${bloodVersion}-macos-arm64.tar.gz";
      hash = "sha256-8hGHioWeLCMKlSCSoQsHl5eDr8GNaKsyH06pJ8PjQ1U=";
    };

    sourceRoot = ".";
    dontStrip = true;

    # blood looks up std-store/ relative to the binary, so keep the unpacked
    # layout intact and symlink only the executable into bin/.
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/libexec/blood" "$out/bin"
      cp -R . "$out/libexec/blood"
      chmod +x "$out/libexec/blood/blood"
      ln -s "$out/libexec/blood/blood" "$out/bin/blood"
      runHook postInstall
    '';

    meta = {
      platforms = [ "aarch64-darwin" ];
    };
  };

  rev = "20e6015cfb496de9fc96e2bc7d61c23a8bcf5eef";
in
stdenv.mkDerivation {
  pname = "git-sap";
  version = "0.1.0-unstable-2026-12-25";

  src = fetchFromGitHub {
    owner = "rtzll";
    repo = "sap";
    inherit rev;
    hash = "sha256-MMbxsT1ZnsmLaM07mDs9U9UgXGuO/dSluCrbXP+tiOg=";
  };

  nativeBuildInputs = [ blood ];

  # package.lock only pins the test-only `verify` package; drop it and
  # test_deps so the release build runs offline in the Nix sandbox.
  postPatch = ''
    rm -f package.lock
    substituteInPlace package.blood \
      --replace-fail '    test_deps: [Dep { name: "verify", source: .Blood }]' ""
  '';

  buildPhase = ''
    runHook preBuild
    export HOME="$TMPDIR"
    blood build --release -o git-sap
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 git-sap "$out/bin/git-sap"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/git-sap" -h | grep -q "git sap"
    runHook postInstallCheck
  '';

  meta = {
    description = "Lightweight Git worktrees using APFS copy-on-write clones on Apple Silicon Macs";
    homepage = "https://github.com/rtzll/sap";
    license = lib.licenses.mit;
    platforms = [ "aarch64-darwin" ];
    mainProgram = "git-sap";
  };
}
