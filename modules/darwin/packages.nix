{
  pkgs,
  hostName ? "",
}:
let
  lib = import ../../lib { inherit (pkgs) lib; };
in
lib.mkPackageList {
  inherit pkgs;
  shared = ../shared/packages;
  extra =
    with pkgs;
    [
      duti
      stress
      terminal-notifier
    ]
    ++ pkgs.lib.optionals (hostName == "knossos") [
      simslim
    ];
}
