{
  lib,
  ...
}:
{
  flake.modules.homeManager.luciole =
    {
      config,
      pkgs,
      ...
    }:
    let
      # 仓库内的脚本目录。用 out-of-store 软链，修改脚本即时生效。
      scriptsDir = "${config.home.homeDirectory}/zno-config/modules/programs/de [nd]/luciole/scripts";

      # 文件名即 Luciole 右键菜单里显示的名字（无扩展名）。
      # 每个脚本会被执行，选中项作为独立参数传入，工作目录为当前面板所在目录。
      scripts = [
        "Extract with PeaZip"
        "Open in Kitty"
        "Open with Winc"
      ];
    in
    {
      home.packages = with pkgs; [
        luciole # Native Wayland file manager using Noctalia rendering and controls
      ];

      xdg.dataFile = lib.listToAttrs (
        map (name: {
          name = "luciole/scripts/${name}";
          value.source = config.lib.file.mkOutOfStoreSymlink "${scriptsDir}/${name}";
        }) scripts
      );
    };
}
