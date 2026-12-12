{
  lib,
  ...
}:
{
  flake.modules.homeManager.xdg-mimes =
    {
      ...
    }:
    with lib;
    let
      defaultApps = {
        browser = [ "brave-origin.desktop" ];
        text = [ "winc.desktop" ];
        image = [ "imv-dir.desktop" ];
        audio = [ "rox.desktop" ];
        video = [ "mpv.desktop" ];
        directory = [ "dev.noctalia.luciole.desktop" ];
        office = [ "wps-office-wps.desktop" ];
        pdf = [ "wps-office-pdf.desktop" ];
        terminal = [ "kitty.desktop" ];
        archive = [ "peazip.desktop" ];
        discord = [ "webcord.desktop" ];
      };

      mimeMap = {
        browser = [
          "text/html"
          "application/xhtml+xml"
          "x-scheme-handler/http"
          "x-scheme-handler/https"
          "x-scheme-handler/about"
          "x-scheme-handler/unknown"
        ];
        text = [
          "text/plain"
          "text/markdown"
          "text/x-shellscript"
          "text/x-python"
          "text/x-csrc"
          "text/x-chdr"
          "text/x-c++src"
          "text/css"
          "text/javascript"
          "text/x-java"
          "text/x-go"
          "text/x-rust"
          "application/json"
          "application/xml"
          "application/javascript"
          "application/x-yaml"
          "application/toml"
          "text/html"
          "application/xhtml+xml"
          "text/x-html"
          "application/sql"
          "text/x-cmake"
          "text/x-makefile"
          "application/x-perl"
          "application/x-php"
        ];
        image = [
          "image/bmp"
          "image/gif"
          "image/jpeg"
          "image/jpg"
          "image/png"
          "image/svg+xml"
          "image/tiff"
          "image/vnd.microsoft.icon"
          "image/webp"
          "image/avif"
          "image/heif"
          "image/jxl"
        ];
        audio = [
          "audio/aac"
          "audio/mpeg"
          "audio/mpg"
          "audio/x-mpeg"
          "audio/mp3"
          "audio/ogg"
          "audio/opus"
          "audio/wav"
          "audio/x-wav"
          "audio/flac"
          "audio/x-flac"
          "audio/x-ape"
          "audio/x-ms-wma"
          "audio/mp4"
          "audio/x-m4a"
          "audio/webm"
          "audio/x-matroska"
          "audio/mpegurl"
          "audio/x-scpls"
        ];
        video = [
          "video/mp2t"
          "video/mp4"
          "video/mpeg"
          "video/ogg"
          "video/webm"
          "video/x-flv"
          "video/x-matroska"
          "video/x-msvideo"
          "video/quicktime"
          "video/x-ms-wmv"
          "video/3gpp"
          "video/x-strm"
        ];
        directory = [ "inode/directory" ];
        office = [
          "application/vnd.oasis.opendocument.text"
          "application/vnd.oasis.opendocument.spreadsheet"
          "application/vnd.oasis.opendocument.presentation"
          "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
          "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
          "application/vnd.openxmlformats-officedocument.presentationml.presentation"
          "application/msword"
          "application/vnd.ms-excel"
          "application/vnd.ms-powerpoint"
          "application/rtf"
          "text/rtf"
          "text/csv"
        ];
        pdf = [ "application/pdf" ];
        terminal = [
          "x-scheme-handler/terminal"
          "application/x-executable"
        ];
        archive = [
          "application/zip"
          "application/rar"
          "application/x-rar"
          "application/7z"
          "application/x-7z-compressed"
          "application/x-tar"
          "application/x-bzip"
          "application/x-bzip2"
          "application/x-gzip"
          "application/x-lzip"
          "application/x-lzma"
          "application/x-xz"
          "application/x-cpio"
          "application/x-compress"
        ];
        discord = [ "x-scheme-handler/discord" ];
      };

      associations =
        with lists;
        listToAttrs (
          flatten (mapAttrsToList (key: map (type: attrsets.nameValuePair type defaultApps."${key}")) mimeMap)
        );
    in
    {
      xdg.configFile."mimeapps.list".force = true;
      xdg.mimeApps.enable = true;
      xdg.mimeApps.associations.added = associations;
      xdg.mimeApps.defaultApplications = associations;

      # === Tell the system that .strm is application/x-strm and video/x-strm ===
      # Otherwise it is treated as text/plain and opened with winc
      xdg.dataFile."mime/packages/strm.xml".text = ''
        <?xml version="1.0" encoding="UTF-8"?>
        <mime-info xmlns='http://www.freedesktop.org/standards/shared-mime-info'>
          <mime-type type='video/x-strm'>
            <comment>STRM Video File</comment>
            <glob pattern='*.strm'/>
          </mime-type>
        </mime-info>
      '';

      home.sessionVariables = {
        # prevent wine from creating file associations
        WINEDLLOVERRIDES = "winemenubuilder.exe=d";
      };
    };
}
