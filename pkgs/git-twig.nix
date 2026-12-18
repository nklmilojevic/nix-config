{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  version = "0.9.0";
  sources = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-Cu9su+NAciESbf2oTSYWb5zN9xz/m9KgIN8VuopGXZE=";
    };
    x86_64-linux = {
      target = "x86_64-unknown-linux-musl";
      hash = "sha256-Jh59l+JuzfBMs0z7LR3g90Qssnkan7uhsqgkU7dwJfo=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-musl";
      hash = "sha256-DtU3vZlrBODIyWwglG1bgcUIhs8Fa0GieJ1c4yKeSHs=";
    };
  };
  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "git-twig: unsupported system ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "git-twig";
  inherit version;

  src = fetchurl {
    url = "https://github.com/leostera/git-twig/releases/download/v${version}/git-twig-v${version}-${source.target}.tar.gz";
    inherit (source) hash;
  };

  sourceRoot = ".";
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 git-twig $out/bin/git-twig
    install -Dm644 git-twig.1 $out/share/man/man1/git-twig.1
    runHook postInstall
  '';

  passthru.update = {
    type = "github-release";
    repo = "leostera/git-twig";
    asset = "git-twig-v{version}-{target}.tar.gz";
    inherit sources;
  };

  meta = {
    description = "Lightweight Git worktrees using native copy-on-write files";
    homepage = "https://github.com/leostera/git-twig";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "git-twig";
  };
}
