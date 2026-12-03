{ config, ... }:
{
  # https://devenv.sh/git-hooks/
  git-hooks.hooks = {
    # Restricted autofix: blank lines around headings (MD022) and lists (MD032) only. The full
    # `--fix` rewrote prose silently (emphasis like *arr, bare URLs); these two rules only add blank lines.
    # Runs before the check hook, so the check sees the fixed file.
    markdownlint-blank-lines = {
      enable = true;
      description = "Autofix blank lines around headings and lists (MD022, MD032) only; other rules stay check-only";
      entry = "${config.git-hooks.hooks.markdownlint.package}/bin/markdownlint --fix --config ${./markdownlint-blank-lines.json}";
      types = [ "markdown" ];
      pass_filenames = true;
      before = [ "markdownlint" ];
    };
    markdownlint = {
      enable = true;
      # Check-only: autofix rewrote prose silently; markdownlint-blank-lines fixes MD022 and MD032 only.
      args = [ ];
      settings.configuration = {
        default = true;
        MD003 = false; # Header style rule disable
        MD005 = false; # Inconsistent indentation rule disable
        MD007 = false; # Unordered list indentation rule disable
        MD013 = false; # Line length rule disable
        MD029 = false; # Ordered list item prefix rule disable
        MD034 = false; # Bare URLs: 173 failed runs, links read fine without angle brackets (owner 2026-12-03, q169)
        MD036 = false; # Emphasis used instead of a header
        MD037 = false; # Autofix rewrites prose like *arr
        MD041 = false; # First line in file should be a top level header
        MD050 = false; # Disable to allow both ** and __ for strong emphasis
        MD060 = false; # Consider first line of file as a header
      };
    };
  };
}
