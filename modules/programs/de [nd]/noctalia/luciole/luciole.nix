{
  flake.modules.homeManager.luciole =
    {
      pkgs,
      ...
    }:
    {
      home.packages = [
        pkgs.luciole # Native Wayland file manager using Noctalia rendering and controls
      ];

      # 整个 scripts/ 目录一次性软链到 store：文件名即菜单显示名，
      xdg.dataFile."luciole/scripts".source = ./scripts;
    };
}
