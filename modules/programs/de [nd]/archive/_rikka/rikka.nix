{
  config,
  inputs,
  ...
}:
let
  configDir = config.flake.meta.mainUser.configDirectory;
in
{
  # Rikka 桌面环境：https://docs.rikka.sh/installation/existing-nixos/
  # 不设置 rikka.inputs.nixpkgs.follows，Rikka 需要它自己锁定的 nixpkgs。
  flake-file.inputs.rikka.url = "github:project-rikka/rikka";

  flake.modules.nixos.rikka =
    { lib, pkgs, ... }:
    let
      # Rikka 的 shell 会优先选择独显，而 compositor 使用连接屏幕的 GPU 渲染。
      # 两者不是同一块 GPU 时，跨厂商 dmabuf 格式不兼容，shell 会黑屏。
      #
      # 这里按 Rikka 自己的 GPU 排序（boot_vga 优先）找出 compositor 会用的
      # 显卡驱动，再把 Vulkan 限制到同一厂商。Rikka 的 direct loader 只认
      # VK_DRIVER_FILES，所以先列出全部 ICD，再用 VK_LOADER_DRIVERS_SELECT
      # 过滤；这样 Intel / AMD / NVIDIA、单卡和混合显卡都适用。
      sessionScript = pkgs.writeShellScriptBin "rikka-session" ''
        for card in /sys/class/drm/card[0-9]*; do
          [ "$(cat "$card/device/boot_vga" 2>/dev/null)" = 1 ] || continue
          driver=$(readlink "$card/device/driver")
          driver=''${driver##*/}
          break
        done

        case "$driver" in
          nvidia) select='nvidia_icd*' ;;
          nouveau) select='nouveau_icd*' ;;
          amdgpu) select='radeon_icd*,amd_icd*' ;;
          radeon) select='radeon_icd*' ;;
          i915) select='intel_icd*,intel_hasvk_icd*' ;;
          xe) select='intel_icd*' ;;
          virtio_gpu) select='virtio_icd*' ;;
          *) exec /run/wrappers/bin/rikka-compositor "$@" ;;
        esac

        icd=/run/opengl-driver/share/vulkan/icd.d
        VK_DRIVER_FILES=$(printf '%s:' "$icd"/*.json)
        export VK_DRIVER_FILES=''${VK_DRIVER_FILES%:}
        export VK_LOADER_DRIVERS_SELECT="$select"

        exec /run/wrappers/bin/rikka-compositor "$@"
      '';

      sessionDesktop = pkgs.runCommand "rikka-session-desktop" {
        passthru.providedSessions = [ "rikka" ];
      } ''
        mkdir -p $out/share/wayland-sessions
        cat > $out/share/wayland-sessions/rikka.desktop <<EOF
        [Desktop Entry]
        Type=Application
        Name=Rikka
        Comment=A Wayland session with a modern UI
        Exec=${sessionScript}/bin/rikka-session
        TryExec=${sessionScript}/bin/rikka-session
        DesktopNames=rikka
        EOF
      '';
    in
    {
      imports = [
        inputs.rikka.nixosModules.default
        # Rikka 的 Settings / Packages 会把设置写入 _config/。
        # 目录名带 `_`，import-tree 会跳过生成的文件，只自动导入本文件。
        ./_config/default.nix
      ];

      rikka = {
        enable = true;

        # 配置不在 /etc/nixos，需要显式告诉 Rikka 仓库位置。
        configuration = {
          flake = configDir;
          modules = "${configDir}/modules/programs/de [nd]/rikka/_config";
        };
      };

      # 用带环境变量的会话项覆盖 Rikka 自带的 rikka.desktop。
      # installedSessions 按 sessionPackages 顺序链接，先到先得。
      environment.systemPackages = [ sessionScript ];
      services.displayManager.sessionPackages = lib.mkBefore [ sessionDesktop ];
    };
}
