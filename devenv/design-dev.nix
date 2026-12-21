# Binaries for building decks and diagrams: Quarto, LibreOffice (soffice), poppler (pdftoppm) and Graphviz (dot).
# Packages only. The Python side (python-pptx, markitdown, ...) comes from the design package's `design[deck]` extra
# through uv, so this module sets no Python interpreter.
#
# Roboto, the brand plot typeface: without it matplotlib falls back to DejaVu Sans (WN deck repo, 12-21: `fc-list`
# found no Roboto on WSL or the laptop). A font in `packages` is not seen by fontconfig, so FONTCONFIG_FILE adds its
# directory and includes the host's own config, which keeps the host fonts visible. matplotlib caches its font list:
# after the first shell with this module, delete `~/.cache/matplotlib/fontlist-*.json` once.
{ pkgs, ... }:
let
  fontsConf = pkgs.writeText "design-fonts.conf" ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <include ignore_missing="yes">/etc/fonts/fonts.conf</include>
      <dir>${pkgs.roboto}/share/fonts</dir>
      <cachedir prefix="xdg">fontconfig</cachedir>
    </fontconfig>
  '';
in
{
  packages = with pkgs; [
    quarto
    libreoffice
    poppler-utils
    graphviz
    fontconfig
    roboto
  ];

  env.FONTCONFIG_FILE = "${fontsConf}";
}
