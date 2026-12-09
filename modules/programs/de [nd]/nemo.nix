{
  flake.modules.homeManager.nemo =
    {
      pkgs,
      ...
    }:
    {
      home.packages = with pkgs; [ nemo-with-extensions ];

      xdg.dataFile = {
        # 1. 使用 PeaZip 解压到当前目录的 Action
        "nemo/actions/peazip_extract.nemo_action".text = ''
          [Nemo Action]
          Name=Extract with PeaZip
          Comment=Extract archive to current folder (supports passwords)
          Exec=peazip -ext2here %F
          Icon-Name=peazip
          Selection=s
          Extensions=zip;7z;rar;tar;gz;bz2;xz;zst;tar.gz;tar.bz2;tar.xz;tar.zst; # 可以再加几个常见后缀
          Quote=double
        '';
        # 2. 在当前目录打开 Kitty 的 Action
        "nemo/actions/kitty_here.nemo_action".text = ''
          [Nemo Action]
          Name=Open in Kitty
          Comment=Open kitty terminal in the current directory
          Exec=kitty --directory %F
          Icon-Name=utilities-terminal
          Selection=any
          Extensions=dir;
          Quote=double
        '';
        # 3. 使用 VS Code 打开文件/目录的 Action
        # "nemo/actions/vscode.nemo_action".text = ''
        #   [Nemo Action]
        #   Name=Open with VSCode
        #   Comment=Open with Visual Studio Code
        #   Exec=code %F
        #   Icon-Name=vscode
        #   Selection=any
        #   Extensions=any;
        #   Quote=double
        # '';
        # 4. 使用 Zed 打开文件/目录
        # "nemo/actions/zed.nemo_action".text = ''
        #   [Nemo Action]
        #   Name=Open with Zed
        #   Comment=Open with Zed Editor
        #   Exec=zeditor --new %F
        #   Icon-Name=zed
        #   Selection=any
        #   Extensions=any;
        #   Quote=double
        # '';
        # 5.使用 Winc 打开文件/目录
        "nemo/actions/winc.nemo_action".text = ''
          [Nemo Action]
          Name=Open with Winc
          Comment=Open with Winc
          Exec=winc %F
          Icon-Name=winc
          Selection=any
          Extensions=any;
          Quote=double
        '';
      };

      dconf.settings = {
        "org/nemo/preferences" = {
          always-use-browser = true;
          # click-double-parent-folder = true;
          close-device-view-on-device-eject = true;
          date-font-choice = "auto-mono";
          date-format = "iso";
          last-server-connect-method = 3;
          quick-renames-with-pause-in-between = true;
          show-edit-icon-toolbar = false;
          show-full-path-titles = false;
          show-hidden-files = true;
          show-home-icon-toolbar = true;
          show-new-folder-icon-toolbar = true;
          show-open-in-terminal-toolbar = false;
          show-search-icon-toolbar = false;
          show-show-thumbnails-toolbar = false;
          thumbnail-limit = 10485760;
        };
        "org/nemo/preferences/menu-config" = {
          background-menu-open-as-root = false;
          selection-menu-open-as-root = false;
          selection-menu-open-in-terminal = false;
          selection-menu-scripts = false;
        };
        "org/nemo/search" = {
          search-reverse-sort = false;
          search-sort-column = "name";
        };
        "org/nemo/window-state" = {
          # maximized = true;
          network-expanded = true;
          side-pane-view = "places";
          sidebar-bookmark-breakpoint = 2;
          sidebar-width = 220;
          start-with-sidebar = true;
        };
      };
    };
}
