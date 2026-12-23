{
  inputs,
  lib,
  ...
}:
{
  flake-file.inputs = {
    mandara = {
      url = "github:theHamdiz/mandara";
    };
  };

  # 系统级：安装 mandara、注册 PAM 锁屏服务 / polkit / portal / 字体，
  # 并启用 Studio 依赖的 AccountsService、GeoClue、UDisks2、UPower 等默认服务。
  # greeter 同时启用，使用 Mandara Login 替代已停用的 noctalia-greeter。
  flake.modules.nixos.mandara =
    {
      pkgs,
      ...
    }:
    {
      imports = [ inputs.mandara.nixosModules.mandara ];

      programs.mandara = {
        enable = true;
        # 与 HM 使用同一份由 mandara flake.lock 构建的包，确保命中 mandara.cachix.org 缓存
        package = inputs.mandara.packages.${pkgs.stdenv.hostPlatform.system}.mandara;
        binaryCache.enable = true; # 从 mandara.cachix.org 拉取预编译包，避免本机编译 Rust
        greeter.enable = true;
      };
    };

  # 用户级：安装到 Home Manager profile；配置放在独立 mandara/ 目录并用
  # out-of-store 软链挂载。
  # 不写入 programs.mandara.settings（否则 Nix 接管配置，Studio 修改无法持久化）；
  # config.toml 仅保留注释，实际壁纸/主题/模板配置均由 Studio GUI 写入该文件。
  # 不启用 HM systemd 服务，由 Niri 配置中的 spawn-at-startup 启动。
  # GTK/Qt 自定义主题模板需在 Studio → Templates → Your templates 中启用：
  # GTK4 同时启用 zno_gtk4_hook 与 zno_gtk4，GTK3 启用 zno_gtk3，
  # Qt 启用 qtct_colors 与 qtct_qss。
  flake.modules.homeManager.mandara =
    { config, pkgs, ... }:
    let
      mandaraDir = "${config.home.homeDirectory}/zno-config/modules/programs/de [nd]/mandara";
      mandaraConfig = "${mandaraDir}/config.toml";
      templatesDir = "${mandaraDir}/templates";

      # 迁移 Mandara 内置集成未覆盖的客户端模板，以及从 Noctalia 迁移的
      # 自定义 GTK/Qt 主题模板；btop/cava 等仍使用 Mandara 内置模板。
      userTemplates = [
        "app-themes.toml"
        "zno-gtk/gtk4-buttons.css"
        "zno-gtk/gtk4-extras.css"
        "zno-gtk/gtk4-imports.css"
        "zno-gtk/gtk4-input.sh"
        "zno-gtk/gtk3-imports.css"
        "qtct/qtct.conf.tmpl"
        "qtct/zno-material.qss.tmpl"
        "fzf/fzf.sh.tmpl"
        "yazi/flavor.toml.tmpl"
        "yazi/theme.toml.tmpl"
        "yazi/tmtheme.xml.tmpl"
        "zen-browser/userChrome.css.tmpl"
        "zen-browser/userContent.css.tmpl"
      ];
    in
    {
      imports = [ inputs.mandara.homeManagerModules.mandara ];

      programs.mandara.enable = true;
      programs.mandara.package = inputs.mandara.packages.${pkgs.stdenv.hostPlatform.system}.mandara;

      xdg.configFile = {
        "mandara/config.toml" = {
          source = lib.mkForce (config.lib.file.mkOutOfStoreSymlink mandaraConfig);
          force = true;
        };
      }
      // lib.listToAttrs (
        map (name: {
          name = "mandara/templates/${name}";
          value.source = config.lib.file.mkOutOfStoreSymlink "${templatesDir}/${name}";
        }) userTemplates
      );
    };
}
