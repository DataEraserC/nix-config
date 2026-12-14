{
  xdg.configFile."mimeapps.list".force = true;

  # manage $XDG_CONFIG_HOME/mimeapps.list
  # xdg search all desktop entries from $XDG_DATA_DIRS, check it by command:
  #  echo $XDG_DATA_DIRS
  # the system-level desktop entries can be list by command:
  #   ls -l /run/current-system/sw/share/applications/
  # the user-level desktop entries can be list by command(user ryan):
  #  ls /etc/profiles/per-user/ryan/share/applications/
  xdg.mimeApps = {
    enable = true;
    associations.added =
      let
        browser = [
          "com.google.Chrome.desktop"
          "org.mozilla.firefox.desktop"
        ];
        editor = [
          "dev.zed.Zed.desktop"
          "nvim.desktop"
          "Helix.desktop"
          "code-insiders.desktop"
          "code.desktop"
        ];
        picture = [ "imv-dir.desktop" ];
        video = [ "mpv.desktop" ];
        audio = [ "mpv.desktop" ];
        office = [
          "onlyoffice-desktopeditors.desktop"
          "writer.desktop"
        ];
        code = [
          "dev.zed.Zed.desktop"
          "nvim.desktop"
          "code-insiders.desktop"
          "code.desktop"
          "Helix.desktop"
        ];
        file-manager = [ "org.gnome.Nautilus.desktop" ];
      in
      {
        # The portal app chooser used by sandboxed apps (e.g. Telegram) lists
        # only these and the types a desktop entry declares, never the defaults
        # below.
        "application/pdf" = [ "org.mozilla.firefox.desktop" ];
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document" = office;
        "application/wps-office.docx" = office;
        "application/x-php" = code;
        "text/plain" = editor;
        "text/x-log" = editor;
        "text/x-diff" = editor;
        "text/x-patch" = editor;
        "text/x-makefile" = editor;
        "application/x-wine-extension-ini" = editor;
      };
    # let `xdg-open` to open the url with the correct application.
    defaultApplications =
      let
        browser = [
          "com.google.Chrome.desktop"
          "org.mozilla.firefox.desktop"
        ];
        editor = [
          "dev.zed.Zed.desktop"
          "nvim.desktop"
          "code-insiders.desktop"
          "code.desktop"
          "Helix.desktop"
        ];
        picture = [ "imv-dir.desktop" ];
        video = [ "mpv.desktop" ];
        audio = [ "mpv.desktop" ];
        office = [
          "onlyoffice-desktopeditors.desktop"
          "writer.desktop"
        ];
        code = [
          "dev.zed.Zed.desktop"
          "nvim.desktop"
          "code-insiders.desktop"
          "code.desktop"
          "Helix.desktop"
        ];
        file-manager = [ "org.gnome.Nautilus.desktop" ];
      in
      {
        "application/json" = browser;
        "application/pdf" = [ "org.mozilla.firefox.desktop" ];

        "text/html" = browser;
        "text/xml" = browser;
        "text/plain" = editor;
        "text/x-log" = editor;
        "text/x-diff" = editor;
        "text/x-patch" = editor;
        "application/xml" = browser;
        "application/xhtml+xml" = browser;
        "application/xhtml_xml" = browser;
        "application/rdf+xml" = browser;
        "application/rss+xml" = browser;
        "application/x-extension-htm" = browser;
        "application/x-extension-html" = browser;
        "application/x-extension-shtml" = browser;
        "application/x-extension-xht" = browser;
        "application/x-extension-xhtml" = browser;
        "application/x-shellscript" = editor;
        "application/x-php" = code;
        "application/x-wine-extension-ini" = editor;

        # define default applications for some url schemes.
        "x-scheme-handler/about" = browser; # open `about:` url with `browser`
        "x-scheme-handler/ftp" = browser; # open `ftp:` url with `browser`
        "x-scheme-handler/http" = browser;
        "x-scheme-handler/https" = browser;
        "x-scheme-handler/zoommtg" = [ "Zoom.desktop" ];
        "x-scheme-handler/zoomus" = [ "Zoom.desktop" ];
        "application/x-zoom" = [ "Zoom.desktop" ];

        # all other unknown schemes will be opened by this default application.
        # "x-scheme-handler/unknown" = editor;

        "x-scheme-handler/tg" = [ "org.telegram.desktop.desktop" ];
        "x-scheme-handler/weixin" = [ "wechat.desktop" ];

        "audio/*" = audio;
        "video/*" = video;
        "image/*" = picture;
        "image/gif" = picture;
        "image/jpeg" = picture;
        "image/png" = picture;
        "image/webp" = picture;
        "image/bmp" = picture;
        "image/tiff" = picture;
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document" = office;
        "application/wps-office.docx" = office;

        "inode/directory" = file-manager;
      };

    associations.removed = {
      # ......
    };
  };
}
