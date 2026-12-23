{
  flake.modules.homeManager.cava = {
    programs.cava = {
      enable = true;

      settings = {
        color = {
          # 由 Mandara GUI 的 cava 集成（Studio → 模板 → Mandara apps）生成
          # ~/.config/cava/themes/mandara。
          # 值里带引号，生成 `theme = "mandara"`，与 Mandara 生成的主题名一致。
          theme = ''"mandara"'';
        };

        # color = {
        #   gradient = 1;
        #   gradient_count = 8;

        #   gradient_color_1 = "'#fb4934'"; # red
        #   gradient_color_2 = "'#fe8019'"; # orange
        #   gradient_color_3 = "'#fabd2f'"; # yellow
        #   gradient_color_4 = "'#b8bb26'"; # bright green
        #   gradient_color_5 = "'#8ec07c'"; # green
        #   gradient_color_6 = "'#83a598'"; # blue
        #   gradient_color_7 = "'#d3869b'"; # purple
        #   gradient_color_8 = "'#ebdbb2'"; # light foreground
        # };
      };
    };
  };
}
