{
  flake.modules.homeManager.fzf = {
    programs.fzf = {
      enable = true;

      enableZshIntegration = true;

      defaultCommand = "fd --hidden --strip-cwd-prefix --exclude .git";

      fileWidget.options = [
        "--preview 'if [ -d {} ]; then eza --tree --color=always {} | head -200; else bat -n --color=always --line-range :500 {}; fi'"
      ];

      changeDirWidget = {
        command = "fd --type=d --hidden --strip-cwd-prefix --exclude .git";
        options = [
          "--preview 'eza --tree --color=always {} | head -200'"
        ];
      };

      ## Theme
      # 如通过 Mandara Studio 导入自定义 fzf 模板，可生成到
      # ~/.config/fzf/themes/mandara.sh，由 zsh 启动时 source 并追加到 FZF_DEFAULT_OPTS。
      defaultOptions = [
        "--border='double' --border-label='' --preview-window='border-sharp' --prompt='> '"
        "--marker='>' --pointer='>' --separator='─' --scrollbar='│'"
        "--info='right'"
        "--bind change:top"
      ];
    };
  };
}
