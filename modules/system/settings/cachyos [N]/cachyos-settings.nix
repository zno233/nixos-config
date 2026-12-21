{
  # CachyOS-Settings 配置集中模块
  # 上游: https://github.com/CachyOS/CachyOS-Settings
  # 版本: master@323f895aa3896bc9f073865df855e6cf05affe37
  # 同步时间: 2026-12-21 20:00 +0800
  # 注释约定: "来源: CachyOS <上游路径> — 用途"
  flake.modules.nixos.cachyos-settings =
    {
      lib,
      ...
    }:
    {
      # ==================== 内核 ====================
      boot = {
        kernelParams = [
          # 来源: CachyOS usr/lib/udev/rules.d/30-zram.rules — 使用 zram 时禁用 zswap，避免干扰 zram 计数
          "zswap.enabled=0"
        ];

        # 来源: CachyOS usr/lib/modprobe.d/blacklist.conf — 拉黑硬件 watchdog，省电并减少中断负担
        blacklistedKernelModules = [
          "iTCO_wdt"
          "wdat_wdt"
          "sp5100_tco"
        ];

        kernel.sysctl = {
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 禁用 NMI watchdog，减少中断与功耗
          "kernel.nmi_watchdog" = 0;
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 允许非特权 user namespace（容器/应用兼容）
          "kernel.unprivileged_userns_clone" = 1;
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 降低控制台内核日志级别
          "kernel.printk" = "3 3 3 3";
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 限制内核指针暴露
          "kernel.kptr_restrict" = 2;
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 允许挂死时安全重启（128+32+16 = reboot/poweroff + SAK + sync）
          "kernel.sysrq" = 176;
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 增大网络设备接收队列，减少丢包
          "net.core.netdev_max_backlog" = 4096;
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 文件句柄上限
          "fs.file-max" = 2097152;

          # 来源: CachyOS usr/lib/udev/rules.d/30-zram.rules — zram 场景优先压缩匿名页而非驱逐文件缓存（上游最终值 150）
          "vm.swappiness" = "150";
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — zram 为随机访问，禁用 swap 预读
          "vm.page-cluster" = "0";
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 降低 VFS inode/dentry 缓存回收倾向
          "vm.vfs_cache_pressure" = "50";
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 后台回写阈值：内存的 3%
          "vm.dirty_background_ratio" = 3;
          # 来源: CachyOS usr/lib/sysctl.d/70-cachyos-settings.conf — 强制回写阈值：内存的 10%
          "vm.dirty_ratio" = 10;
        };
      };

      # 来源: CachyOS usr/lib/modprobe.d/nvidia.conf + README.md — NVIDIA 模块参数通过 NixOS 原生 hardware.nvidia.moduleParams 配置在 modules/hosts/linux-laptop [N]/hardware.nix

      # ==================== ZRAM / Swap ====================
      # 来源: CachyOS usr/lib/systemd/zram-generator.conf — zram 参数对齐见 modules/system/settings/desktop [N]/zram.nix

      # ==================== THP / 临时文件 ====================
      systemd.tmpfiles.rules = [
        # 来源: CachyOS usr/lib/tmpfiles.d/thp.conf — 优化 tcmalloc 应用性能，THP defrag 设为 defer+madvise
        "w! /sys/kernel/mm/transparent_hugepage/defrag - - - - defer+madvise"
        # 来源: CachyOS README.md（THP Shrinker）— 内核 6.12+ 优化 THP 内存占用，max_ptes_none=409
        "w! /sys/kernel/mm/transparent_hugepage/khugepaged/max_ptes_none - - - - 409"
        # 来源: CachyOS usr/lib/tmpfiles.d/coredump.conf — coredump 保留 3 天
        "e /var/lib/systemd/coredump - - - 3d"
      ];

      # ==================== systemd / 日志 / OOM ====================
      # 来源: CachyOS usr/lib/systemd/journald.conf.d/00-journal-size.conf — 限制 journal 占用 50M
      services.journald.settings.Journal.SystemMaxUse = "50M";

      systemd.settings.Manager = {
        # 来源: CachyOS usr/lib/systemd/system.conf.d/10-limits.conf — 系统级文件句柄上限 2048:2097152
        DefaultLimitNOFILE = "2048:2097152";
        # 来源: CachyOS usr/lib/systemd/system.conf.d/00-timeout.conf — 系统级 stop 超时 10s
        DefaultTimeoutStopSec = "10s";
      };

      systemd.user.settings.Manager = {
        # 来源: CachyOS usr/lib/systemd/user.conf.d/10-limits.conf — 用户级文件句柄上限 1024:1048576
        DefaultLimitNOFILE = "1024:1048576";
        # 来源: CachyOS usr/lib/systemd/user.conf.d/00-timeout.conf — 用户级 stop 超时 10s
        DefaultTimeoutStopSec = "10s";
      };

      # 来源: CachyOS usr/lib/systemd/system/user@.service.d/delegate.conf — 完整 cgroup 委托
      systemd.services."user@".serviceConfig.Delegate = "cpu cpuset io memory pids";

      # 来源: CachyOS usr/lib/systemd/system/rtkit-daemon.service.d/override.conf — 降低日志噪音
      systemd.services.rtkit-daemon.serviceConfig.LogLevelMax = "info";

      # 来源: CachyOS usr/lib/systemd/user-generators/cachyos-oomd-generator — systemd-oomd 基础启用见 modules/system/settings/desktop [N]/systemd-oomd.nix
      # 以下 slice 配置对齐 CachyOS 的 oomd 策略
      # 补齐 NixOS 原生 enableUserSlices 未包含的 ManagedOOMSwap=kill
      systemd.user.units."slice".text = lib.mkForce ''
        [Slice]
        ManagedOOMSwap=kill
        ManagedOOMMemoryPressure=kill
        ManagedOOMMemoryPressureLimit=80%
      '';

      # 来源: CachyOS usr/lib/systemd/system/system.slice.d/10-oomd-per-slice-defaults.conf — 允许 system.slice 在 swap 压力下触发 OOM kill（内存压力阈值 80% 由 NixOS 模块生成）
      systemd.slices.system.sliceConfig.ManagedOOMSwap = "kill";

      # 来源: CachyOS usr/lib/systemd/user/session.slice.d/10-ignore-session-slice.conf — 忽略用户 session.slice 的 OOM 评分
      # 注意: user manager 的 session.slice；systemd.user.slices 的键会自动补全 .slice 后缀
      systemd.user.slices.session.sliceConfig.ManagedOOMPreference = "omit";

      # ==================== udev ====================
      services.udev.extraRules = ''
        # 来源: CachyOS usr/lib/udev/rules.d/61-writeback-limits.rules — 为可移动/HDD/SD/eMMC/USB 设备设置每设备脏页上限
        ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", ATTR{removable}=="1", ATTR{bdi/strict_limit}="1", ATTR{bdi/max_bytes}="268435456"
        ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="sd[a-z]*", ATTR{queue/rotational}=="1", ATTR{bdi/strict_limit}="1", ATTR{bdi/max_bytes}="268435456"
        ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="mmcblk[0-9]*", ATTR{bdi/strict_limit}="1", ATTR{bdi/max_bytes}="268435456"
        ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", ENV{ID_BUS}=="usb", ATTR{bdi/strict_limit}="1", ATTR{bdi/max_bytes}="16777216"

        # 来源: CachyOS usr/lib/udev/rules.d/40-hpet-permissions.rules + usr/lib/udev/rules.d/99-cpu-dma-latency.rules — 将 rtc0/hpet/cpu_dma_latency 加入 audio 组，供音频低延迟使用
        KERNEL=="rtc0", GROUP="audio"
        KERNEL=="hpet", GROUP="audio"
        DEVPATH=="/devices/virtual/misc/cpu_dma_latency", OWNER="root", GROUP="audio", MODE="0660"
      '';
    };
}
