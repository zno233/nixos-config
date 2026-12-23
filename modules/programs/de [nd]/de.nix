{
  inputs,
  ...
}:
{
  flake.modules.nixos.de = {
    imports = with inputs.self.modules.nixos; [
      wm
      mandara # 替代 noctalia-greeter（Mandara Login）
      # noctalia-greeter
      # plasma
    ];
  };

  flake.modules.homeManager.de = {
    imports = with inputs.self.modules.homeManager; [
      ### shared
      bat # better cat command
      btop # resouces monitor
      cava # audio visualizer
      fastfetch # fetch tool
      fzf # fuzzy finder
      ghostty # terminal
      # gnome # gnome apps
      # gtk # gtk theme
      kitty # terminal
      luciole # file manager
      nemo # file manager
      # wm # window manager
      xdg-mimes # xdg config
      theme # theme
      zsh # shell

      ### using shell (only one active)
      # clavis
      mandara # 替代 noctalia
      # noctalia
      # inir

      ### de without shell
      #hyprlock
      #rofi # launcher
      #wm/hyprland/scripts/scripts # personal scripts
      #swaylock # lock screen
      #swayosd # brightness / volume wiget
      #swaync  # notification deamon
      #vicinae # launcher
      #waybar-niri # status bar
      #waypaper # GUI wallpaper picker

      # optinal
      #fish
      #micro # nano replacement
    ];
  };
}
