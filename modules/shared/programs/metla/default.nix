# metla: finds finished git worktrees and sweeps stale build artifacts and caches.
{ inputs, ... }:
{
  imports = [ inputs.metla.homeManagerModules.default ];

  programs.metla = {
    enable = true;
    schedule.enable = true;
    settings.sweep = {
      low_disk_gb = 60;
      target_free_gb = 100;
    };
  };
}
