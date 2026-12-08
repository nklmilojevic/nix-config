_: {
  config = {
    programs.bat = {
      enable = true;
    };

    programs.fish = {
      shellAliases = {
        cat = "bat --paging=never --style plain";
      };
    };
  };
}
