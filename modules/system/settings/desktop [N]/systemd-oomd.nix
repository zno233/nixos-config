{
  flake.modules.nixos.systemd-oomd = {
    # 启用 systemd-oomd 防止内存耗尽导致系统挂起
    # 与 CachyOS 对齐的 slice 策略见 modules/system/settings/cachyos [N]/cachyos-settings.nix
    systemd.oomd = {
      enable = true;
      enableRootSlice = true;
      enableSystemSlice = true;
      enableUserSlices = true;
    };
  };
}
