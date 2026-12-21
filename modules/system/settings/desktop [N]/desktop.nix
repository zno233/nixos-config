{
  inputs,
  ...
}:
{
  flake.modules.nixos.settings-desktop = {
    imports = with inputs.self.modules.nixos; [
      bluetooth
      cachyos-settings
      fcitx5
      fonts
      graphics
      sessionVariables
      systemd-oomd
      xdg
      zram
    ];
  };
}
