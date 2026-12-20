{
  lib,
  stdenv,
  fetchurl,
  installShellFiles,
}:
let
  version = "3.5.0";
  sources = {
    x86_64-linux = {
      target = "x86_64-unknown-linux-gnu";
      hash = "sha256-WbnPu/oj8g1HUGxoiwwqheMtvonDS/OfdQNW4ngRbCw=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-gnu";
      hash = "sha256-4BjaH75WIqea6Y9FO8mB8KYvSzBgjJESol8Ig8jnIGY=";
    };
    x86_64-darwin = {
      target = "x86_64-apple-darwin";
      hash = "sha256-Q8w/YuMaOBIF0XHkfKN9lfQ0rM+ZhAeRKSjwTOxXyEw=";
    };
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-SG/auf486GfnPU9oohRXxyCSFupajQbasbboGdUuxdM=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "mailersend: unsupported system ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "mailersend";
  inherit version;

  src = fetchurl {
    url = "https://github.com/mailersend/mailersend-cli/releases/download/v${version}/mailersend-${source.target}.tar.gz";
    inherit (source) hash;
  };

  sourceRoot = "mailersend-${source.target}";

  nativeBuildInputs = [ installShellFiles ];

  installPhase = ''
    runHook preInstall
    install -Dm755 mailersend $out/bin/mailersend
    runHook postInstall
  '';

  # Only on darwin: the linux release binaries are not patched for Nix, so they
  # cannot run in the build sandbox.
  postInstall = lib.optionalString stdenv.hostPlatform.isDarwin ''
    installShellCompletion --cmd mailersend \
      --bash <($out/bin/mailersend completion bash) \
      --fish <($out/bin/mailersend completion fish) \
      --zsh <($out/bin/mailersend completion zsh)
  '';

  passthru.update = {
    type = "github-release";
    repo = "mailersend/mailersend-cli";
    asset = "mailersend-{target}.tar.gz";
    inherit sources;
  };

  meta = {
    description = "Command-line interface for the MailerSend API";
    homepage = "https://github.com/mailersend/mailersend-cli";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "mailersend";
  };
}
