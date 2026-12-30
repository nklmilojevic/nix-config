# Encrypted external NVMe volume mounted at ~/dev. The passphrase lives in the
# System keychain (service "dev-volume"); /etc/fstab holds the mount options.
{
  lib,
  user,
  hostName,
  ...
}:
let
  volumeUuid = "2538B428-693A-45EB-9F6C-2B299FFB1A83";
  mountPoint = "/Users/${user}/dev";
in
lib.mkIf (hostName == "knossos") {
  # Runs before login, so ~/dev is there after a headless restart. A failed run
  # is retried, which covers an enclosure that appears late.
  launchd.daemons.dev-volume = {
    script = ''
      set -o pipefail

      if /sbin/mount | /usr/bin/grep -qF " on ${mountPoint} (apfs"; then
        exit 0
      fi

      if /usr/sbin/diskutil info ${volumeUuid} | /usr/bin/grep -qE 'FileVault: +Yes \(Unlocked\)'; then
        exec /usr/sbin/diskutil mount -mountPoint ${mountPoint} ${volumeUuid}
      fi

      /usr/bin/security find-generic-password -s dev-volume -w /Library/Keychains/System.keychain |
        /usr/sbin/diskutil apfs unlockVolume ${volumeUuid} -user disk -stdinpassphrase -mountpoint ${mountPoint}
    '';
    serviceConfig = {
      RunAtLoad = true;
      KeepAlive.SuccessfulExit = false;
      ThrottleInterval = 10;
      StandardOutPath = "/var/log/dev-volume.log";
      StandardErrorPath = "/var/log/dev-volume.log";
    };
  };
}
