# devenv modules

Source of the public repo jakobbuch/devenv-nix-environments, kept in the NixOS flake as a git subtree. Projects
import it as `github:jakobbuch/devenv-nix-environments`.

- Edit here only; a push of the flake's master publishes it (`scripts/devenv-modules-publish.sh`). A commit made in
  the public repo itself blocks the next publish.
- No changelog or versions.
- The `devenv-modules-shell` hook enters `test-project/local` when a commit touches this folder.
