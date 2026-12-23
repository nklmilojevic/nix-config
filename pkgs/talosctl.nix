{
  lib,
  stdenv,
  fetchurl,
  installShellFiles,
}:
let
  version = "1.14.9";
  sources = {
    aarch64-linux = {
      target = "linux-arm64";
      hash = "sha256-51RQZhuMOoFCcv7rtzwgar5sNaahTnriQRugrO+DUSk=";
    };
    x86_64-linux = {
      target = "linux-amd64";
      hash = "sha256-CKkJ1E8BuegIc0zvTQbIlouYxFGK8qJvmLy9IcfhEvg=";
    };
    x86_64-darwin = {
      target = "darwin-amd64";
      hash = "sha256-wMMg1bl24y1GqNsfc68BokbClUJKV0coCznc8vN2T20=";
    };
    aarch64-darwin = {
      target = "darwin-arm64";
      hash = "sha256-KiRSZW4n4CHjR7W3HDZxDFnsZgwNnNNCEl0Lid+bg+o=";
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
