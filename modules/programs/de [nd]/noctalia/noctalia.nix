{
  lib,
  ...
}:
{
  # flake-file.inputs = {
  #   noctalia = {
  #     url = "github:noctalia-dev/noctalia/cachix";
  #   };
  # };

  flake.modules.homeManager.noctalia =
    {
      config,
      pkgs,
      ...
    }:
    let
      noctaliaConfig = "${config.home.homeDirectory}/zno-config/modules/programs/de [nd]/noctalia/config.toml";
      templatesDir = "${config.home.homeDirectory}/zno-config/modules/programs/de [nd]/noctalia/templates";

      # zno 模板：zno-palette / zno-gtk 改写自 aohg-noctalia-themes
      # （调色板 / GTK4 窗口按钮 / Firefox·Zen 窗口按钮），其余为
      # 迁移自 Stylix 的 fzf / yazi / Zen 配色模板。
      # 用 out-of-store 软链，改仓库里的模板即时生效。
      userTemplates = [
        "zno-palette/zno.toml"
        "zno-gtk/gtk4-buttons.css"
        "zno-gtk/gtk4-extras.css"
        "zno-gtk/gtk4-input.sh"
        "zno-gtk/firefox-buttons.css"
        "zno-gtk/firefox-input.sh"
        "zno-gtk/firefox-apply.sh"
        "gtk-imports.css"
        "gtk3-imports.css"
        "qtct/qtct.conf.tmpl"
        "qtct/zno-material.qss.tmpl"
        "fzf/fzf.sh.tmpl"
        "yazi/flavor.toml.tmpl"
        "yazi/tmtheme.xml.tmpl"
        "yazi/theme.toml.tmpl"
        "zen-browser/userChrome.css.tmpl"
        "zen-browser/userContent.css.tmpl"
      ];
    in
    {
      home.packages = [
        pkgs.qt6Packages.qt6ct # for icon theme
        # pkgs.app2unit # Launch Desktop Entries (or arbitrary commands) as Systemd user units
      ];

      programs.noctalia = {
        enable = true;
      };

      xdg.configFile = {
        "noctalia/config.toml" = {
          source = lib.mkForce (config.lib.file.mkOutOfStoreSymlink "${noctaliaConfig}");
          force = true;
        };
      }
      // lib.listToAttrs (
        map (name: {
          name = "noctalia/templates/${name}";
          value.source = config.lib.file.mkOutOfStoreSymlink "${templatesDir}/${name}";
        }) userTemplates
      );
    };
}
