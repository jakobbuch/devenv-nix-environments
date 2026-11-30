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
    inputs.templates.devenvModules.claude-md-sync-hooks
    inputs.templates.devenvModules.repo-hygiene-hooks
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

  # `devenv test` (the flake's devenv-modules-shell hook) runs this: a module script that only breaks when called
  # (md-preview was the literal string 'pkgs.glow $1' until 2026-11-30) fails here.
  enterTest = ''
    for s in md-preview installLocalHooks fixHooks; do
      command -v "$s" >/dev/null || { echo "enterTest: script $s missing from PATH"; exit 1; }
    done
    probe=$(mktemp -d)
    printf '# devenv-probe\n' > "$probe/p.md"
    md-preview "$probe/p.md" | grep -q devenv-probe || { echo "enterTest: md-preview did not render"; exit 1; }
    rm -r "$probe"
  '';
}
