{
  flake.modules.nixos.zram =
    {
      lib,
      ...
    }:
    {
      # Zram 配置：纯内存压缩方案
      # 参数与 CachyOS usr/lib/systemd/zram-generator.conf 对齐（见 cachyos-settings 模块注释）
      zramSwap = {
        enable = true;
        algorithm = "zstd";
        # 16G 内存，zstd 压缩比通常 2:1~3:1，100% 是合理选择
        # （若为 32G+ 内存，建议降至 50% 左右，避免元数据开销和极端 OOM 风险）
        memoryPercent = 100;
        priority = 100;
      };

      # 本机 zram 相关额外调优（CachyOS 项集中放在 cachyos-settings 模块）
      boot.kernel.sysctl = {
        # mmap 映射数上限：Steam 重度游戏 / JVM / 模拟器易打满默认 65530
        # SteamOS 同款值，无副作用
        "vm.max_map_count" = "1048576";
      };

      # 显式禁用磁盘 swap
      swapDevices = lib.mkForce [ ];
    };
}
