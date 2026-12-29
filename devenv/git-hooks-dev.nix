{
  pkgs,
  ...
}:
{
  # https://devenv.sh/packages/
  packages = with pkgs; [
    # Shell development tools
    shellcheck
    shfmt
  ];

  # https://devenv.sh/git-hooks/
  git-hooks = {
    hooks = {
      # Bash/Shell hooks
      shellcheck.enable = true;
    };
    install.enable = true;
  };

  # https://devenv.sh/scripts/
  scripts = {
    # Fix git hooks
    fixHooks = {
      exec = ''
        pushd "$DEVENV_ROOT"
        # The input name differs per consumer (devenv-modules, devenv-nix-environments): read it from devenv.yaml.
        input=$(awk '/^  [A-Za-z0-9_-]+:[[:space:]]*(#.*)?$/ { k = $1; sub(":.*", "", k) }
          /devenv-nix-environments|devenv-modules/ && /url:/ { print k; exit }' devenv.yaml 2>/dev/null)
        if [ -n "$input" ]; then
          echo "Updating devenv input $input..."
          devenv update "$input"
        else
          echo "No devenv-nix-environments input found in devenv.yaml; updating all inputs..."
          devenv update
        fi
        echo "Unsetting core.hooksPath and reinstalling hooks..."
        git config --unset core.hooksPath
        prek install --overwrite
        echo "Git hooks fixed and updated!"
        popd
      '';
      description = "Update devenv inputs, unset core.hooksPath and reinstall prek hooks";
    };
  };
}
