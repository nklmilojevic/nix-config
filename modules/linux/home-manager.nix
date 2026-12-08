{
  pkgs,
  user ? "nkl",
  ...
}:
{
  home = {
    username = user;
    homeDirectory = "/home/${user}";
    packages = pkgs.callPackage ./packages.nix { };
  };

  imports = [
    ../shared/home-manager.nix
  ];
}
