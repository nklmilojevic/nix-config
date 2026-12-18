final: _prev:
let
  entries = builtins.readDir ./.;
  isPackageFile =
    name: type: type == "regular" && name != "default.nix" && builtins.match ".+\\.nix" name != null;
  packageFiles = builtins.filter (name: isPackageFile name entries.${name}) (
    builtins.attrNames entries
  );
  toAttr = file: {
    name = builtins.substring 0 (builtins.stringLength file - 4) file;
    value = final.callPackage (./. + "/${file}") { };
  };
in
builtins.listToAttrs (map toAttr packageFiles)
