{
  description = "Standard development environments (devenv) for Python, LaTeX, Nix and more";

  outputs = _: {
    # Export modules for other projects' devenv.nix
    devenvModules = {
      python = ./devenv/python-dev.nix;
      latex = ./devenv/latex-dev.nix;
      nix = ./devenv/nix-dev.nix;
      markdown = ./devenv/markdown-dev.nix;
      bifrost = ./devenv/bifrost-dev.nix;
      git-hooks = ./devenv/git-hooks-dev.nix;
      nix-hooks = ./devenv/nix-hooks-dev.nix;
      python-hooks = ./devenv/python-hooks-dev.nix;
      markdown-hooks = ./devenv/markdown-hooks-dev.nix;
      local-hooks = ./devenv/local-hooks-dev.nix;
      claude-md-sync-hooks = ./devenv/claude-md-sync-hooks-dev.nix;
      repo-hygiene-hooks = ./devenv/repo-hygiene-hooks-dev.nix;
      design = ./devenv/design-dev.nix;
    };
  };
}
