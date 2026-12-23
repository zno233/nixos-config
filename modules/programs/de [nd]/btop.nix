{
  flake.modules.homeManager.btop =
    {
      pkgs,
      ...
    }:
    {
      programs.btop = {
        enable = true;

        settings = {
          # 由 Mandara GUI 的 btop 集成（Studio → 模板 → Mandara apps）生成
          # ~/.config/btop/themes/mandara.theme
          color_theme = "mandara";
          theme_background = false;
          update_ms = 500;
          rounded_corners = false;
        };
      };

      home.packages = with pkgs; [ nvtop ];
    };
}
