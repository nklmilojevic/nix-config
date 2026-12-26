# git-sap: APFS copy-on-write Git worktrees for Apple Silicon Macs.
{ pkgs, ... }:
{
  home.packages = [ pkgs.git-sap ];

  home.file = {
    ".agents/skills/git-sap/SKILL.md".source = ./SKILL.md;
    ".claude/skills/git-sap/SKILL.md".source = ./SKILL.md;
    ".gemini/config/skills/git-sap/SKILL.md".source = ./SKILL.md;
    ".pi/agent/skills/git-sap/SKILL.md".source = ./SKILL.md;
  };
}
