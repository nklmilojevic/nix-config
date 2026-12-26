{
  lib,
  stdenv,
  fetchurl,
  installShellFiles,
}:
let
  version = "1.15.0";
  sources = {
    aarch64-linux = {
      target = "linux-arm64";
      hash = "sha256-A597gx2ruWp4EdnnMwqXTpy/Ftbm+BQGpUsaR+wUY5k=";
    };
    x86_64-linux = {
      target = "linux-amd64";
      hash = "sha256-YJ3jTQSE34bt1wx1tnGOXecmDxHKe1XNaLxinY/M2No=";
    };
    x86_64-darwin = {
      target = "darwin-amd64";
      hash = "sha256-FZ17wW7RvxZ7aVu/RSA3KT2c3FsSYhsi/zt2ZubUtKc=";
    };
    aarch64-darwin = {
      target = "darwin-arm64";
      hash = "sha256-CRKKvcAiEa1G/0Bh/ds15nf4mbActNJ+uIApoKn+iOY=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "talosctl: unsupported system ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "talosctl";
  inherit version;

  src = fetchurl {
    url = "https://github.com/siderolabs/talos/releases/download/v${version}/talosctl-${source.target}";
    inherit (source) hash;
  };

  nativeBuildInputs = [ installShellFiles ];

  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 $src $out/bin/talosctl
    runHook postInstall
  '';

  postInstall = lib.optionalString (stdenv.buildPlatform.canExecute stdenv.hostPlatform) ''
    installShellCompletion --cmd talosctl \
      --bash <($out/bin/talosctl completion bash) \
      --zsh <($out/bin/talosctl completion zsh) \
      --fish <($out/bin/talosctl completion fish)
  '';

  passthru.update = {
    type = "github-release";
    repo = "siderolabs/talos";
    asset = "talosctl-{target}";
    inherit sources;
  };

  meta = {
    description = "CLI for Talos Linux - the Kubernetes operating system";
    homepage = "https://www.talos.dev/";
    license = lib.licenses.mpl20;
    platforms = builtins.attrNames sources;
    mainProgram = "talosctl";
  };
}
