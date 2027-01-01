# External NVMe CI volume mounted at ~/ci (outside /Volumes so LaunchAgents
# running under changing Nix store paths do not hit macOS Removable Volumes TCC).
{
  lib,
  user,
  hostName,
  ...
}:
let
  volumeUuid = "5E790BA4-922A-4571-B057-F965E9D89C55";
  mountPoint = "/Users/${user}/ci";
in
lib.mkIf (hostName == "knossos") {
  launchd.daemons.ci-volume = {
    script = ''
      set -euo pipefail

      if /sbin/mount | /usr/bin/grep -qF " on ${mountPoint} (apfs"; then
        exit 0
      fi

      /bin/mkdir -p ${lib.escapeShellArg mountPoint}
      /usr/sbin/chown ${lib.escapeShellArg "${user}:staff"} ${lib.escapeShellArg mountPoint}

      if /usr/sbin/diskutil info ${volumeUuid} | /usr/bin/grep -qE 'Mounted: +Yes'; then
        /usr/sbin/diskutil unmount ${volumeUuid}
      fi

      /usr/sbin/diskutil mount -mountPoint ${lib.escapeShellArg mountPoint} ${volumeUuid}
      /sbin/mount | /usr/bin/grep -qF " on ${mountPoint} (apfs"
    '';
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive.SuccessfulExit = false;
      ThrottleInterval = 10;
      StandardOutPath = "/var/log/ci-volume.log";
      StandardErrorPath = "/var/log/ci-volume.log";
    };
  };
}
