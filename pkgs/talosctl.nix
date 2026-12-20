{
  lib,
  stdenv,
  fetchurl,
  installShellFiles,
}:
let
  version = "1.14.8";
  sources = {
    aarch64-linux = {
      target = "linux-arm64";
      hash = "sha256-jMuzjc6SJi9y8fUgsZxkwfdMrp8h40GfhqrxcMsAg7A=";
    };
    x86_64-linux = {
      target = "linux-amd64";
      hash = "sha256-yxP0hB2cQXY79elaigab+sXV6RS7mdTQ89U847Y6fs4=";
    };
    x86_64-darwin = {
      target = "darwin-amd64";
      hash = "sha256-RfJaqCMocJrNyOdTO855ipeNw7zAR3akLxZi/tsz+YM=";
    };
    aarch64-darwin = {
      target = "darwin-arm64";
      hash = "sha256-NtfUC+11zgPpqOeLeCt9VrddgZ/i/idEc4gUnkq4PIQ=";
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
