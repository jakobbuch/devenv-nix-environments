{ inputs, lib, ... }:
{
  imports = [
    inputs.templates.devenvModules.python
    inputs.templates.devenvModules.latex
    inputs.templates.devenvModules.nix
    inputs.templates.devenvModules.markdown
    inputs.templates.devenvModules.bifrost
    inputs.templates.devenvModules.git-hooks
    inputs.templates.devenvModules.nix-hooks
    inputs.templates.devenvModules.python-hooks
    inputs.templates.devenvModules.markdown-hooks
    inputs.templates.devenvModules.local-hooks
  ];

  # This project sits inside the NixOS flake's git repo: devenv's install task would replace the flake's own
  # .git/hooks/pre-commit (measured 2026-11-28, devenv 2.4.0). `git-hooks.install.enable` does not gate that task,
  # so it is replaced; the hook config is still generated.
  tasks."devenv:git-hooks:install".exec =
    lib.mkForce "echo 'test-project: hook install skipped (nested repo)'";

  enterShell = ''
    echo "Test project shell started"
    echo "Testing uv accessibility:"
    uv --version
    echo "Testing nixfmt accessibility:"
    nixfmt --version
  '';
}
