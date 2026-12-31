{
  lib,
  stdenv,
  fetchurl,
  installShellFiles,
}:
let
  version = "18.30.1";
  sources = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-tVGqeYJ83mk1/uvDtV1Xqbcdq9Ry8ShoXYBliZ96UIg=";
    };
    x86_64-linux = {
      target = "x86_64-unknown-linux-musl";
      hash = "sha256-GGIDZlWzqm02CJoAeXJlSgcDNUYDan6aP48uq/m2/Og=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-musl";
      hash = "sha256-sgnIgC4YdTfAYkF7TGxrfdeli5VC5gWDU3nfaHtMRgA=";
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
