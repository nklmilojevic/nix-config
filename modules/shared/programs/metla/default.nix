# metla: finds finished git worktrees and sweeps stale build artifacts and caches.
{ inputs, ... }:
{
  imports = [ inputs.metla.homeManagerModules.default ];

  programs.metla = {
    enable = true;
    schedule = {
      enable = true;
      interval = 3600;
    };
    settings.sweep = {
      low_disk_gb = 40;
      artifact_age = "24h";
      pressure_artifact_age = "1h";
    };
  };
}
