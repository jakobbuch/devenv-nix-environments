{
  inputs,
  lib,
  config,
  ...
}:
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
    inputs.templates.devenvModules.design
  ];

  # This project sits inside the NixOS flake's git repo: devenv's install task would replace the flake's own
  # .git/hooks/pre-commit (measured 2026-11-28, devenv 2.4.0). `git-hooks.install.enable` does not gate that task,
  # so it is replaced; the hook config is still generated.
  tasks."devenv:git-hooks:install".exec =
    lib.mkForce "echo 'test-project: hook install skipped (nested repo)'";

  # prek runs hooks from the git root, the flake: unscoped, they lint and rewrite the whole flake, and a lock bump here
  # with newer tools reformatted 105 flake .py files and reported 108 ty errors (2026-11-30). Scope them to this dir;
  # probe.py gives the python hooks a file to check. claude-md-sync stays repo-wide: the flake runs the same hook.
  git-hooks.hooks =
    let
      here = "^devenv-modules/test-project/local/";
    in
    {
      nil.files = lib.mkForce "${here}.*\\.nix$";
      nixfmt.files = lib.mkForce "${here}.*\\.nix$";
      statix.files = lib.mkForce "${here}.*\\.nix$";
      markdownlint.files = lib.mkForce "${here}.*\\.md$";
      markdownlint-blank-lines.files = lib.mkForce "${here}.*\\.md$";
      ruff.files = lib.mkForce here;
      ruff-format.files = lib.mkForce here;
      shellcheck.files = lib.mkForce here;
      ty = {
        files = lib.mkForce "${here}.*\\.py$";
        entry = lib.mkForce "uv run ty check devenv-modules/test-project/local";
      };
    };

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
    # The fixture .python-version (3.12) must select the module's Python. PATH is no witness (other tools may shadow
    # python), so ask the configured package.
    got=$(${config.languages.python.package}/bin/python --version)
    case "$got" in
      "Python 3.12."*) ;;
      *) echo "enterTest: module python is '$got', .python-version says 3.12"; exit 1 ;;
    esac
    ! command -v helloDevenv >/dev/null || { echo "enterTest: helloDevenv is still on PATH"; exit 1; }
    probe=$(mktemp -d)
    printf '# devenv-probe\n' > "$probe/p.md"
    md-preview "$probe/p.md" | grep -q devenv-probe || { echo "enterTest: md-preview did not render"; exit 1; }
    rm -r "$probe"
    # The design module's deck binaries: fails naming any that is missing.
    sh ${../../scripts/check-design-module.sh} || { echo "enterTest: design module binaries missing"; exit 1; }
    sh ${../../scripts/check-design-module.sh} --self-test || { echo "enterTest: check-design-module self-test failed"; exit 1; }
  '';
}
