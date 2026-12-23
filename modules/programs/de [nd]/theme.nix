{
  flake.modules.homeManager.theme =
    {
      pkgs,
      config,
      lib,
      ...
    }:
    {
      # 桌面主题的静态部分：光标、图标、GTK/Qt 框架配置。
      # GTK 基础颜色由 Mandara Studio → Templates → Mandara apps 的内置 GTK
      # 集成生成；GTK 字阶/圆角/阴影/窗口按钮与 Qt 配色/QSS 由从 Noctalia
      # 迁移来的自定义模板生成（见 mandara/templates/）。这里不写构建时配色。

      home.packages = with pkgs; [
        bibata-cursors
      ];

      # 光标：与之前 Stylix 的设置保持一致
      home.pointerCursor = {
        enable = true;
        name = "Bibata-Modern-Ice";
        package = pkgs.bibata-cursors;
        size = 22;
        gtk.enable = true;
        x11.enable = true;
      };

      gtk = {
        enable = true;

        # 正文按 Material 3 的 body medium（14px ≈ 11pt）取整。
        # 字体层级由迁移的 GTK 自定义模板（zno-gtk/gtk4-imports.css /
        # gtk3-imports.css）控制，因为 GTK 的字体选项只有全局字号，做不到分组件。
        font = {
          name = "sans-serif";
          size = 11;
        };

        # 默认暗色：写入 gtk-3.0 / gtk-4.0 的 settings.ini
        # （color-scheme=prefer-dark + gtk-application-prefer-dark-theme=1）。
        colorScheme = "dark";

        iconTheme = {
          name = "Papirus-Dark";
          package = pkgs.papirus-icon-theme.override { color = "green"; };
        };

        # GTK3 用 adw-gtk3 提供基础 Adwaita 外观，颜色由 Mandara 的 GTK
        # 集成（gtk-3.0/mandara-colors.css 及 gtk.css 中的 @import）叠加
        theme = {
          name = "adw-gtk3-dark";
          package = pkgs.adw-gtk3;
        };

        # GTK4 不需要主题包：libadwaita 只认 CSS，且若 theme 非空 HM 会生成
        # gtk-4.0/gtk.css，与 Mandara 的 GTK 集成写入的 @import 争抢该文件。
        gtk4.theme = null;

        gtk2 = {
          # 外部程序（如 kde-gtk-config）可能改写 ~/.gtkrc-2.0，导致激活时
          # 因旧备份 .gtkrc-2.0.hm-backup 冲突而失败，这里强制覆盖不备份。
          force = true;
          extraConfig = ''
            gtk-enable-animations = 1
            gtk-primary-button-warps-slider = 1
            gtk-toolbar-style = 3
            gtk-menu-images = 1
            gtk-button-images = 1
            gtk-cursor-blink = 1
            gtk-cursor-blink-time = 1000
          '';
        };
      };

      # 桌面 portal、libadwaita 和部分应用通过 gsettings 读配色偏好，
      # 与 gtk.colorScheme 一起把系统默认固定为暗色。
      dconf.settings."org/gnome/desktop/interface".color-scheme = "prefer-dark";

      # Qt：使用 qtct + Breeze，配色读取 Mandara 自定义模板 qtct_colors 写出的
      # colors/zno.conf（独立文件名，避免与内置 Qt 集成的 mandara.conf 冲突）；
      # QSS 由 qtct_qss 模板写出并通过 qt6ct 的 Interface.stylesheets 注入。
      qt = {
        enable = true;
        platformTheme.name = "qtct";
        style.name = "Breeze";

        qt5ctSettings = {
          Appearance = {
            custom_palette = true;
            style = "Breeze";
            standard_dialogs = "xdgdesktopportal";
            icon_theme = "Papirus-Dark";
            color_scheme_path = "${config.home.homeDirectory}/.config/qt5ct/colors/zno.conf";
          };
          # qtct 只提供 general / fixed 两档字号（qt6ct 的 fontspage 只读写这两个键），
          # 所以 Qt 侧按 Material 3 的 body medium（14px ≈ 11pt）和等宽文本设置；
          # 标题、tooltip 等角色 Qt 会从 general 派生，无法单独指定。
          Fonts = {
            general = ''"sans-serif,11"'';
            fixed = ''"monospace,10"'';
          };
        };

        qt6ctSettings = {
          Appearance = {
            custom_palette = true;
            style = "Breeze";
            standard_dialogs = "xdgdesktopportal";
            icon_theme = "Papirus-Dark";
            color_scheme_path = "${config.home.homeDirectory}/.config/qt6ct/colors/zno.conf";
          };
          # qtct 只提供 general / fixed 两档字号（qt6ct 的 fontspage 只读写这两个键），
          # 所以 Qt 侧按 Material 3 的 body medium（14px ≈ 11pt）和等宽文本设置；
          # 标题、tooltip 等角色 Qt 会从 general 派生，无法单独指定。
          Fonts = {
            general = ''"sans-serif,11"'';
            fixed = ''"monospace,10"'';
          };
          # Material 3 的形状/间距/状态 QSS，由 Mandara 自定义模板 qtct_qss
          # 生成到 mandara/templates/qtct/zno-material.qss.tmpl 对应的输出路径。
          # qt6ct 会通过 qApp->setStyleSheet 把它注入所有 Qt Widgets 应用。
          Interface.stylesheets = [
            "${config.home.homeDirectory}/.config/qt6ct/qss/zno-material.qss"
          ];
        };
      };

      # qt6ct 的平台主题插件只服务 Qt6；Qt5 应用会回退到默认样式。
      home.sessionVariables.QT_QPA_PLATFORMTHEME = lib.mkForce "qt6ct";
      systemd.user.sessionVariables.QT_QPA_PLATFORMTHEME = lib.mkForce "qt6ct";
    };
}
