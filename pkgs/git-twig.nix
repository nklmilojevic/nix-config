{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:
let
  version = "0.6.0";
  sources = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-O8bqXp1cKz7B9BTgQ8VPZLraKS39GhraJxN1SWgDY34=";
    };
    x86_64-linux = {
      target = "x86_64-unknown-linux-gnu";
      hash = "sha256-yftqqsmz6LM6/NGF8M3xwIA6tyT3FsgsT3oZJQKbiWU=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-gnu";
      hash = "sha256-3Upvg3VdbN0QJ8IaLcHnCsZD4RSvdRUjxjJS1X36nOw=";
    };
  };
  source =
    sources.${stdenv.hostPlatform.system}
      or (throw "git-twig: unsupported system ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation {
  pname = "git-twig";
  inherit version;

  src = fetchurl {
    url = "https://github.com/leostera/git-twig/releases/download/v${version}/git-twig-v${version}-${source.target}.tar.gz";
    inherit (source) hash;
  };

  sourceRoot = ".";

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isLinux [ autoPatchelfHook ];
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [ stdenv.cc.cc.lib ];

  installPhase = ''
    runHook preInstall
    install -Dm755 git-twig $out/bin/git-twig
    install -Dm644 git-twig.1 $out/share/man/man1/git-twig.1
    runHook postInstall
  '';

  meta = {
    description = "Lightweight Git worktrees using native copy-on-write files";
    homepage = "https://github.com/leostera/git-twig";
    license = lib.licenses.mit;
    platforms = builtins.attrNames sources;
    mainProgram = "git-twig";
  };
}
