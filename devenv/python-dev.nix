{
  pkgs,
  lib,
  config,
  ...
}:
let
  buildPackages = with pkgs; [
    graphviz-nox
    pkg-config
    stdenv.cc
    libuv
    zlib
    pandoc
    librsvg
  ];
  # Project root `.python-version` picks the Python (format: see README); absent, devenv's default applies.
  versionFile = "${config.devenv.root}/.python-version";
  pythonAttr =
    let
      firstLine = lib.head (lib.splitString "\n" (builtins.readFile versionFile));
      m = builtins.match "([0-9]+)\\.([0-9]+)(\\..*)?[[:space:]]*" firstLine;
    in
    if m == null then
      throw "${versionFile}: first line '${firstLine}' is not X.Y or X.Y.Z"
    else
      "python${lib.elemAt m 0}${lib.elemAt m 1}";
in
{
  # https://devenv.sh/reference/options/#cachix
  cachix.enable = true;

  # https://devenv.sh/basics/
  env = {
    LD_LIBRARY_PATH = "${pkgs.lib.makeLibraryPath buildPackages}:${pkgs.stdenv.cc.cc.lib}/lib";
    # Add these for building C extensions
    LIBRARY_PATH = "${pkgs.lib.makeLibraryPath buildPackages}";
    CPATH = "${pkgs.lib.makeSearchPathOutput "dev" "include" buildPackages}";
  };

  # https://devenv.sh/packages/
  packages =
    with pkgs;
    [
      # define packages to be installed in the environment here
      uv
      ruff
      gnused
      util-linuxMinimal
    ]
    ++ buildPackages;

  # https://devenv.sh/languages/
  languages.python = {
    enable = true;
    uv = {
      enable = true;
      sync.enable = true;
      sync.arguments = lib.mkDefault [ "--quiet" ];
    };
    # mkDefault: a project's own `languages.python.package` wins over the file.
    package = lib.mkIf (builtins.pathExists versionFile) (
      lib.mkDefault (
        pkgs.${pythonAttr}
          or (throw "${versionFile} selects pkgs.${pythonAttr}, which nixpkgs does not have")
      )
    );
    # add predefined libraries to the python environment, like c libraries for numpy, etc.
    libraries = buildPackages;
  };

  dotenv.enable = true;

  # https://devenv.sh/scripts/
  scripts = {
    # Python environment management
    uvReset = {
      exec = ''
        echo "Removing old virtual environment..."
        rm -rf .venv
        rm -rf .devenv/state/venv
        echo "Creating new virtual environment with current Python..."
        uv venv
        echo "Syncing dependencies..."
        uv sync
        echo "Virtual environment recreated successfully!"
        echo "Activating Python virtual environment"
        if [ -f .devenv/state/venv/bin/activate ]; then
          source .devenv/state/venv/bin/activate
        fi
      '';
      description = "Recreate the Python virtual environment";
    };

    # Update UV manages packages
    uvUpdate = {
      exec = ''
        uv lock --upgrade
        uv sync
      '';
      description = "Update UV managed packages";
    };
  };

  # The banner is for people: a piped `devenv shell -- <cmd>` prints only the command's output.
  # Activation stays outside the guard so the venv is active on a non-terminal shell too.
  enterShell = ''
    if [ -t 1 ]; then
      echo "Update nixpkgs with 'devenv update'."
      echo "After updating, run 'uvReset' to recreate the Python environment if python was updated."
      echo "If git hooks fail with stale paths, run 'fixHooks'."
    fi

    if [ -f .devenv/state/venv/bin/activate ]; then
      [ -t 1 ] && echo "Activating Python virtual environment..."
      source .devenv/state/venv/bin/activate
    elif [ -t 1 ]; then
      echo "Python virtual environment not found. Run 'uvReset' to create it."
    fi

    if [ -t 1 ]; then
      echo "Python environment managed by $(uv --version)"
      echo "Use 'uv run python' to execute Python scripts."
      echo "If you get interpreter path errors, run 'uvReset' to recreate the venv."
      uv --version
      uv run python --version

      echo
      echo "Helper scripts:"
      ${pkgs.gnused}/bin/sed -e 's| |••|g' -e 's|=| |' <<EOF | ${pkgs.util-linuxMinimal}/bin/column -t | ${pkgs.gnused}/bin/sed -e 's|^| |' -e 's|••| |g'
    ${lib.generators.toKeyValue { } (lib.mapAttrs (_: value: value.description) config.scripts)}
    EOF
      echo
    fi
  '';
}
