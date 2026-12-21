{
  inputs,
  ...
}:
{
  flake-file.inputs = {
    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";
  };

  flake.modules.nixos.systemd-boot =
    {
      pkgs,
      ...
    }:
    {
      nixpkgs = {
        overlays = [
          inputs.nix-cachyos-kernel.overlays.pinned
        ];
      };

      boot = {
        kernel.sysctl = {
          # 提高 inotify 文件监视器上限，防止 Vite 等前端开发工具报 ENOSPC 错误
          # Linux 默认值为 8192，对现代前端项目（node_modules 文件众多）远远不够
          "fs.inotify.max_user_watches" = 524288;

          # 开启 cake + bbr
          "net.core.default_qdisc" = "cake"; # 低延迟公平分配
          "net.ipv4.tcp_congestion_control" = "bbr"; # 高效利用带宽
          "net.ipv4.tcp_fastopen" = 3; # 减少握手延迟
        };

        # 核心系统配置
        #kernelPackages = pkgs.linuxPackages_zen;
        kernelPackages = pkgs.cachyosKernels.linuxPackages-cachyos-latest-lto-x86_64-v3;
        # supportedFilesystems = [ "ntfs3" ];
        kernelParams = [
          # 基础优化
          "quiet"
          # "loglevel=3"
          # "splash"
          "console=tty1"
          # 无需手动启用 lru_gen / transparent_hugepage，
          # CachyOS 内核已默认开启 MGLRU（0x0007）与 THP=always（defer+madvise）
          # split_lock_mitigate=0、watermark_boost_factor=0 亦为内核默认
        ];
        consoleLogLevel = 3;
        # initrd.kernelModules = [ "nvidia" ];

        # systemd-boot 引导加载器配置
        loader = {
          systemd-boot.enable = true;
          grub.enable = false;

          efi.canTouchEfiVariables = true;
          efi.efiSysMountPoint = "/boot";

          systemd-boot.configurationLimit = 8;
        };

        plymouth.enable = true;
      };

      # 其余来自 CachyOS 的设置（sysctl / watchdog 黑名单 / 文件描述符上限等）
      # 统一放在 modules/system/settings/cachyos [N]/cachyos-settings.nix
    };
}
