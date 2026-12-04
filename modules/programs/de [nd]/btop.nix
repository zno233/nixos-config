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
          # 由 Noctalia 内置 btop 模板实时生成 themes/noctalia.theme
          color_theme = "noctalia";
          theme_background = false;
          update_ms = 500;
          rounded_corners = false;
        };
      };

      home.packages = with pkgs; [ nvtop ];
    };
}
