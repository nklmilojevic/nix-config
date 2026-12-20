{
  lib,
  stdenv,
  fetchurl,
  installShellFiles,
}:
let
  version = "2.0.0";
  sources = {
    x86_64-linux = {
      target = "x86_64-unknown-linux-gnu";
      hash = "sha256-Izz73HSWs/L6kpDSGFU6KQ76mUvsFuRzorCWNNarGxY=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-gnu";
      hash = "sha256-292Pv9Li3I5tx8xYalMEGasP/6/cOldnPsVlyysLsps=";
    };
    x86_64-darwin = {
      target = "x86_64-apple-darwin";
      hash = "sha256-DZByEits2ctnhzD7L0rCvG/y0Fai+1G8jeBP0Kxqos8=";
    };
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-3mmlu4leb0QruLKFUJvJOFW154t5MQiLvXwApUdd1NE=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "mailerlite: unsupported system ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "mailerlite";
  inherit version;

  src = fetchurl {
    url = "https://github.com/mailerlite/mailerlite-cli/releases/download/v${version}/mailerlite-${source.target}.tar.gz";
    inherit (source) hash;
  };

  sourceRoot = "mailerlite-${source.target}";

  nativeBuildInputs = [ installShellFiles ];

  installPhase = ''
    runHook preInstall
    install -Dm755 mailerlite $out/bin/mailerlite
    runHook postInstall
  '';

  # Only on darwin: the linux release binaries are not patched for Nix, so they
  # cannot run in the build sandbox.
  postInstall = lib.optionalString stdenv.hostPlatform.isDarwin ''
    installShellCompletion --cmd mailerlite \
      --bash <($out/bin/mailerlite completion bash) \
      --fish <($out/bin/mailerlite completion fish) \
      --zsh <($out/bin/mailerlite completion zsh)
  '';

  passthru.update = {
    type = "github-release";
    repo = "mailerlite/mailerlite-cli";
    asset = "mailerlite-{target}.tar.gz";
    inherit sources;
  };

  meta = {
    description = "Command-line interface for the MailerLite API";
    homepage = "https://github.com/mailerlite/mailerlite-cli";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "mailerlite";
  };
}
