# Binaries for building decks and diagrams: Quarto, LibreOffice (soffice), poppler (pdftoppm) and Graphviz (dot).
# Packages only. The Python side (python-pptx, markitdown, ...) comes from the design package's `design[deck]` extra
# through uv, so this module sets no Python interpreter.
{ pkgs, ... }:
{
  packages = with pkgs; [
    quarto
    libreoffice
    poppler-utils
    graphviz
  ];
}
