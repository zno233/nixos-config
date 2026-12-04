{
  flake.modules.homeManager.stylix =
    {
      pkgs,
      config,
      lib,
      ...
    }:
    let
      # Noctalia 生成的配色方案路径
      noctaliaGenerated = ./noctalia/generated/stylix-base16.yaml;
    in
    {
      # 1. 基础包
      home.packages = with pkgs; [
        # 光标
        bibata-cursors
      ];

      # 2. 启用并配置 Stylix
      stylix = {
        enable = true;
        autoEnable = false;
        # enableReleaseChecks = false;

        # 【基础壁纸设置】基于一张图片来提取/匹配主题色
        # image = ../../../wallpapers/otherWallpaper/others/anime-girls-cat-girl-white-rose-nature-kawaii-skirt.jpg;

        # 【暗黑主题方案】- 从 Noctalia 生成的配色读取
        base16Scheme = noctaliaGenerated;
        polarity = "dark";

        # 【全局光标同步】
        cursor = {
          name = "Bibata-Modern-Ice";
          package = pkgs.bibata-cursors;
          size = 22;
        };

        # 【字体防冲突优化】
        # 名字全部填标准的 Fontconfig 别名，确保 100% 触发你 NixOS 系统级配置的中西文回落链。
        # 这里的 package 属性仅作为 Nix 语法编译的“占位符”，不会与系统发生冲突。
        fonts = {
          monospace = {
            package = pkgs.maple-mono.NF;
            name = "monospace"; # 自动走系统里的 [ "Asuka Mono", "Noto Sans Mono" ... ]
          };

          sansSerif = {
            package = pkgs.noto-fonts;
            name = "sans-serif"; # 自动走系统里的 [ "HarmonyOS Sans SC" "Noto Sans CJK SC" ]
          };

          serif = {
            package = pkgs.lxgw-wenkai-screen;
            name = "serif"; # 自动走系统里的 [ "LXGW WenKai Screen", "Noto Serif CJK SC" ... ]
          };

          emoji = {
            package = pkgs.noto-fonts-color-emoji;
            name = "emoji"; # 自动走系统里的 [ "Noto Color Emoji" ]
          };

          # 由 Stylix 统一接管的高级字体大小调校
          sizes = {
            applications = 12;
            terminal = 15;
            desktop = 12;
          };
        };
      };

      # 默认关闭所有 targets，按需开启
      stylix.targets = {
        # # 编辑器
        # vscode.enable = true;
        # zed.enable = true;
        # helix.enable = true;
        # neovim.enable = true;

        # # 终端
        # kitty.enable = true;
        # ghostty.enable = true;
        # starship.enable = true;

        # # 应用
        # spicetify.enable = true;
        yazi.enable = true;
        btop.enable = true;
        fzf.enable = true;
        cava.enable = true;

        zen-browser = {
          enable = true;
          profileNames = [ "default" ];
        };

        # 桌面环境
        gtk = {
          enable = true;
          # aohg-noctalia-themes 的 GTK4 窗口按钮/圆角，由 noctalia 模板渲染到
          # ~/.config/gtk-4.0/aohg*.css；此处只负责在 gtk.css 里引入。
          extraCss = ''
            @import url("aohg.css");
            @import url("aohg-extras.css");
          '';
        };
        qt = {
          enable = true;
          standardDialogs = "xdgdesktopportal";
        };
      };

      # 3. GTK 微调
      # Stylix 会自动生成符合颜色主题的极简 GTK 主题，我们只需要把图标注入进去
      gtk = {
        enable = true;
        iconTheme = {
          name = "Papirus-Dark";
          package = pkgs.papirus-icon-theme.override { color = "green"; };
        };

        gtk2 = {
          # 外部程序（如 kde-gtk-config）可能改写 ~/.gtkrc-2.0，导致激活时
          # 因旧备份 .gtkrc-2.0.hm-backup 冲突而失败，这里强制覆盖不备份。
          force = true;

          # 仅包含 HM 不会自动生成的非重复键（font/theme/icon/cursor 由上方生成），
          # 保持与 gtk-3.0/4.0 的 settings.ini 一致。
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

      # Qt：Kvantum 的主题在构建时生成，颜色无法跟随 Noctalia 实时切换。
      # 改用 qtct + Fusion，直接读取 Noctalia 内置 qt 模板实时写出的
      # colors/noctalia.conf。platformTheme 仍保持 qtct 以便 stylix 生成
      # 图标/字体等 qtct 配置，运行时环境变量单独指向 qt6ct。
      qt = {
        style.name = lib.mkForce "Fusion";
        qt5ctSettings.Appearance.color_scheme_path = "${config.home.homeDirectory}/.config/qt5ct/colors/noctalia.conf";
        qt6ctSettings.Appearance.color_scheme_path = "${config.home.homeDirectory}/.config/qt6ct/colors/noctalia.conf";
      };

      # qt6ct 的平台主题插件只服务 Qt6；Qt5 应用会回退到默认样式。
      home.sessionVariables.QT_QPA_PLATFORMTHEME = lib.mkForce "qt6ct";
      systemd.user.sessionVariables.QT_QPA_PLATFORMTHEME = lib.mkForce "qt6ct";
    };
}
