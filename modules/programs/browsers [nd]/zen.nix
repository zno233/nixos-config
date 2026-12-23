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

    # zno 窗口按钮样式（改写自 aohg-noctalia-themes）由 firefox-apply.sh 复制到
    # profile 的 chrome/ 目录；Zen 配色 CSS 由 Noctalia 模板实时生成。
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
