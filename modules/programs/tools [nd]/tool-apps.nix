{
  flake.modules.homeManager.tool-apps =
    {
      pkgs,
      ...
    }:
    {
      home.packages = with pkgs; [
        ## ── System ───────────────────────────────────────────────────
        dconf-editor # dconf GUI
        mission-center # system monitor (GUI)
        bleachbit # system cleaner
        gnome-disk-utility # disk management

        ## ── File / Archive ──────────────────────────────────────────
        peazip # archive extractor

        ## ── Desktop ─────────────────────────────────────────────────
        nwg-look # GTK theme selector
        font-manager # font management
        zenity # dialog boxes
        localsend # local file sharing
        mark-shot # screenshot, annotation and screen recording tool

        ## ── Calculator ──────────────────────────────────────────────
        qalculate-qt # scientific calculator

        ## ── Downloader ─────────────────────────────────────────────────
        qbittorrent-enhanced # BitTorrent client
        fluxdown # Rust-powered multi-protocol download manager with GPUI interface

        ## ── Proxy ─────────────────────────────────────────────
        # gui-for-singbox

        ## ── Development ─────────────────────────────────────────────
        # ldtk # level editor
        # tiled # tile map editor

        ## ── Misc ────────────────────────────────────────────────────
        # shell-rs # SSH host manager: terminal, SFTP and port forwarding
        # maa-cli # MaaAssistantArknights
        # windterm # terminal emulator
        # snipaste # screenshot tool
      ];
    };
}
