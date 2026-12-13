{
  flake.modules.nixos.services =
    {
      ...
    }:
    {
      services = {
        gvfs.enable = true;

        gnome.gnome-keyring.enable = true;

        dbus.enable = true;
        fstrim.enable = true; # 定期回收 SSD 上不再使用的空间
        irqbalance.enable = true; # 提升 IRQ 响应

        logind = {
          settings.Login = {
            HandlePowerKey = "ignore";
            KillUserProcesses = true;
          };
        };

        udisks2.enable = true;
        # seatd.enable = true;
      };

    };
}
