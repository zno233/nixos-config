{
  inputs,
  lib,
  ...
}:
{
  flake-file.inputs = {
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake/beta";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        home-manager.follows = "home-manager";
      };
    };
  };
  flake.modules.homeManager.zen = {
    imports = [ inputs.zen-browser.homeModules.beta ];

    programs.zen-browser.enable = true;

    # 窗口按钮样式 zno-buttons.css 及配色 CSS 位于 profile 的 chrome/ 目录。
    # 旧的 Noctalia 模板已停用；如需自动配色，可在 Mandara Studio 中导入自定义模板
    # 生成 zen-colors.css / zen-content-colors.css（模板语法与旧 Noctalia 不同）。
    programs.zen-browser.profiles.default = {
      userChrome = lib.mkAfter ''
        @import url("zno-buttons.css");
        @import url("zen-colors.css");
      '';

      userContent = lib.mkAfter ''
        @import url("zen-content-colors.css");
      '';

      settings = {
        "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
        "devtools.chrome.enabled" = true;
        # 页面内容跟随暗色（0=dark, 1=light, 2=system）
        "layout.css.prefers-color-scheme.content-override" = 0;
        "ui.systemUsesDarkTheme" = 1;
      };
    };
  };
}
