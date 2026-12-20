{
  lib,
  stdenv,
  fetchurl,
  installShellFiles,
}:
let
  version = "18.29.0";
  sources = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-IpIj6Gp/omXBaOZEoXRSpjxWqq1b7WaC7UfkOqpZX/0=";
    };
    x86_64-linux = {
      target = "x86_64-unknown-linux-musl";
      hash = "sha256-abGcS07tEdzqQT0bQzZMsLMbZJufyC69FtVbH34D63Q=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-musl";
      hash = "sha256-G9aO81s5GI0ARmS1pmIn9/4sc7WZ/fW038oFifzNezw=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "atuin: unsupported system ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "atuin";
  inherit version;

  src = fetchurl {
    url = "https://github.com/atuinsh/atuin/releases/download/v${version}/atuin-${source.target}.tar.gz";
    inherit (source) hash;
  };

  sourceRoot = "atuin-${source.target}";

  nativeBuildInputs = [ installShellFiles ];

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 atuin $out/bin/atuin
    runHook postInstall
  '';

  postInstall = lib.optionalString (stdenv.buildPlatform.canExecute stdenv.hostPlatform) ''
    $out/bin/atuin gen-completions -s bash > atuin.bash
    $out/bin/atuin gen-completions -s zsh > atuin.zsh
    $out/bin/atuin gen-completions -s fish > atuin.fish
    installShellCompletion --cmd atuin \
      --bash atuin.bash \
      --zsh atuin.zsh \
      --fish atuin.fish
  '';

  passthru.update = {
    type = "github-release";
    repo = "atuinsh/atuin";
    asset = "atuin-{target}.tar.gz";
    inherit sources;
  };

  meta = {
    description = "Atuin - magical shell history";
    homepage = "https://github.com/atuinsh/atuin";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "atuin";
  };
}
