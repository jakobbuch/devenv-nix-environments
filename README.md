# Devenv Nix Environments

Standardized [devenv.sh](https://devenv.sh) shell modules for specialized
development environments.

## Modules

The following modules are available under the `devenvModules` output:

- **python**: Python environment using `uv` and common build libraries; a `.python-version` file in the project root selects the Python minor.
- **latex**: LaTeX development environment.
- **nix**: Nix development tools (`nil`, `nixfmt`, `statix`).
- **markdown**: Markdown editing tools.
- **design**: Binaries for decks and diagrams (Quarto, LibreOffice, poppler, Graphviz) and the Roboto font.
- **bifrost**: Environment for the Bifrost project.
- **git-hooks**: Base git-hooks configuration.
- **python-hooks**: Python-specific pre-commit (prek) hooks (ruff, ruff-format, ty).
- **nix-hooks**: Nix-specific pre-commit (prek) hooks (nil, nixfmt, statix).
- **markdown-hooks**: Markdown-specific pre-commit (prek) hooks. `markdownlint-blank-lines` fixes blank lines around
  headings and lists (MD022, MD032). `markdownlint` only reports (no `--fix`); to fix the rest, run
  `markdownlint --fix -c <config>` with the config path from the generated hook's `entry`. Bare `markdownlint` uses
  its own defaults (an 80-column MD013) instead of this module's config.
- **local-hooks**: Auto-installs git hooks via pre-commit in local repositories (fail-safe).
- **claude-md-sync-hooks**: Keeps every AGENTS.md readable by Claude Code, which reads it natively unless a root
  CLAUDE.md is present.
- **repo-hygiene-hooks**: Opt-in grep-based hooks: no-tracked-secrets, kernel-device-names, nix-gotchas,
  claude-permissions.

## How to use

In your project's `devenv.yaml`, add this repository as an input. Then, import
the desired module(s) in your `devenv.nix`.

### Example `devenv.yaml`

```yaml
inputs:
  devenv-modules:
    url: github:jakobbuch/devenv-nix-environments
  # Needed by the hook modules (git-hooks, *-hooks).
  git-hooks:
    url: github:cachix/git-hooks.nix
    inputs:
      nixpkgs:
        follows: nixpkgs
```

### Example `devenv.nix`

```nix
{ inputs, ... }: {
  imports = [
    inputs.devenv-modules.devenvModules.python
    inputs.devenv-modules.devenvModules.git-hooks
    inputs.devenv-modules.devenvModules.python-hooks
  ];
}
```

To pick up a newer version, run `devenv update devenv-modules` in your project.

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE)
file for details.
