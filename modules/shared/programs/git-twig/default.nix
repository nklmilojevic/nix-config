# git-twig: copy-on-write Git worktrees for coding agents.
{ pkgs, ... }:
let
  skill = pkgs.runCommand "git-twig-skill.md" { } ''
    ${pkgs.git-twig}/bin/git-twig skill > "$out"
  '';
in
{
  home.packages = [ pkgs.git-twig ];

  home.file = {
    ".agents/skills/git-twig/SKILL.md".source = skill;
    ".claude/skills/git-twig/SKILL.md".source = skill;
  };
}
