{
  flake.modules.homeManager.media-apps =
    {
      pkgs,
      ...
    }:
    {
      home.packages = with pkgs; [
        ## ── Image ────────────────────────────────────────────────────
        # gimp # image editor
        photocraft # native image editor with layered PSD/PSB support
        pix # image viewer (Linux Mint)
        imv # image viewer (Wayland)
        # digikam # photo manager

        ## ── Video player ────────────────────────────────────────────
        (pkgs.mpv.override {
          scripts = [ pkgs.mpvScripts.mpris ];
        })
        mpv-handler # mpv URL handler
        vlc # media player
        # video-trimmer

        ## ── Audio player ────────────────────────────────────────────
        fooyin # foobar2k-like
        rox # music player using gpui
        # splayer-next # music player
        lyren # Lightweight Wayland music player built with C++26, Vulkan and PipeWire
        # spotify
        # tauon # local music player
        # gapless

        ## ── Streaming / Media service ───────────────────────────────
        tsukimi # Emby client
        # kazumi # anime streaming

        ## ── Recording / Editing ─────────────────────────────────────
        obs-studio # screen recording/streaming
        audacity # audio editor

        ## ── Misc ────────────────────────────────────────────────────
        # frame-media-converter # Native desktop interface for FFmpeg media conversion
        # media-downloader
        # soundwireserver
      ];
    };
}
