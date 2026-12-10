#!/usr/bin/env bash

set -eu -o pipefail

step() {
  echo ""
  echo "===> $*"
}

ok() {
  echo "  [ok] $*"
}

note() {
  echo "  [note] $*"
}

die() {
  echo "Error: $*" >&2
  exit 1
}

require_interactive() {
  if [[ ! -t 0 || ! -t 1 ]]; then
    die "project initialization requires an interactive terminal"
  fi
}

confirm_initialization() {
  local answer
  read -r -p "  Apply these changes? [Y/n] " answer
  if [[ -n "$answer" && ! "$answer" =~ ^[Yy]$ ]]; then
    die "project initialization cancelled"
  fi
}

# Go refuses a module path element whose name, up to the first dot, is a
# reserved Windows device name (case-insensitive), for example aux or nul.x.
# This check cannot call go: the toolchain is installed after this step.
reject_reserved_windows_names() {
  local element
  local elements

  IFS=/ read -r -a elements <<< "$1"
  for element in "${elements[@]}"; do
    case "${element%%.*}" in
      [Cc][Oo][Nn] | [Pp][Rr][Nn] | [Aa][Uu][Xx] | [Nn][Uu][Ll] | [Cc][Oo][Mm][1-9] | [Ll][Pp][Tt][1-9])
        die "Go module path is invalid: path element \"$element\" is reserved on Windows (con, prn, aux, nul, com1-com9, lpt1-lpt9, with or without an extension)"
        ;;
    esac
  done
}

# A library is imported by its module path. Go refuses to depend on a module
# whose path breaks the rules below (go get and require fail with "malformed
# module path"), although the library itself builds. They are the module path
# rules of Go that the checks in initialize_project do not cover:
#   - the first element has a dot and no uppercase letters;
#   - no element starts with a dot;
#   - no element ends with a tilde and digits before its first dot, which would
#     look like a Windows short name;
#   - a last element that looks like a version (v, digits and dots) is a major
#     version of 2 or higher, with no leading zero and no dot: v0 and v1 take
#     no suffix.
# This check cannot call go: the toolchain is installed after this step.
reject_unimportable_module_path() {
  local first="${1%%/*}"
  local last="${1##*/}"
  local short_name_pattern='~[0-9]+$'
  local version_like_pattern='^v[0-9.]+$'
  local major_version_pattern='^v([2-9]|[1-9][0-9]+)$'
  local element
  local elements
  local name

  [[ "$first" == *.* ]] ||
    die "Go module path is invalid: the first path element \"$first\" must contain a dot (as in github.com/<owner>/<repo>), or no other module can import the library"
  [[ "$first" != *[[:upper:]]* ]] ||
    die "Go module path is invalid: the first path element \"$first\" cannot have uppercase letters, or no other module can import the library"

  IFS=/ read -r -a elements <<< "$1"
  for element in "${elements[@]}"; do
    [[ "$element" != .* ]] ||
      die "Go module path is invalid: path element \"$element\" cannot start with a dot, or no other module can import the library"
    name="${element%%.*}"
    [[ ! "$name" =~ $short_name_pattern ]] ||
      die "Go module path is invalid: path element \"$element\" looks like a Windows short name (before its first dot, it cannot end with a tilde and digits)"
  done

  if [[ "$last" =~ $version_like_pattern && ! "$last" =~ $major_version_pattern ]]; then
    die "Go module path is invalid: \"/$last\" is not a valid major version suffix (v0 and v1 take no suffix; from v2 on, use /v2, /v3, ... with no leading zero and no dot)"
  fi
}

initialize_project() {
  local template_module="github.com/prefeitura-rio/go-library-template"
  local package_name
  local module_path

  if ! grep -q "$template_module" go.mod; then
    return
  fi

  require_interactive

  [[ -f go.mod && -f devenv.nix && -f mylibrary.go && -f mylibrary_test.go ]] || die "template library files are missing"

  read -r -p "Package name: " package_name
  [[ "$package_name" =~ ^[a-z][a-z0-9_]*$ ]] || die "package name must be a valid lowercase Go identifier"
  [[ "$package_name" != *_* ]] || die "package name cannot contain underscores: Go style (staticcheck ST1003) rejects them in package names"
  case "$package_name" in
    break|default|func|interface|select|case|defer|go|map|struct|chan|else|goto|package|switch|const|fallthrough|if|range|type|continue|for|import|return|var)
      die "package name cannot be a Go keyword"
      ;;
    testing|t|got)
      die "package name cannot be '$package_name': it collides with an identifier in the generated test file"
      ;;
    init)
      die "package name cannot be 'init': Go does not allow importing a package as init"
      ;;
    main)
      die "package name cannot be 'main': a main package is a program and cannot be imported as a library"
      ;;
  esac
  [[ "$package_name" != "mylibrary" ]] || die "package name cannot be the template placeholder"
  [[ ! -e "$package_name.go" && ! -e "${package_name}_test.go" ]] || die "target package files already exist"

  read -r -p "Go module path: " module_path
  [[ "$module_path" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*(/[A-Za-z0-9._~-]+)+$ ]] || die "Go module path is invalid"
  [[ "$module_path" != *. && "$module_path" != *./* ]] ||
    die "Go module path is invalid: no path component may end with a dot"
  reject_reserved_windows_names "$module_path"
  reject_unimportable_module_path "$module_path"
  [[ "$module_path" != "$template_module" ]] || die "Go module path cannot be the template placeholder"

  echo ""
  echo "Initializing project from template..."
  echo ""
  echo "  Package name  : $package_name"
  echo "  Go module path: $module_path"
  echo ""
  echo "  Changes to apply:"
  echo "    rename  mylibrary.go       -> $package_name.go"
  echo "    rename  mylibrary_test.go  -> ${package_name}_test.go"
  echo "    update  package clauses and doc comment"
  echo "    update  go.mod and test import"
  echo "    update  devenv.nix           (name field)"

  confirm_initialization

  mv mylibrary.go "$package_name.go"
  mv mylibrary_test.go "${package_name}_test.go"
  sed -i "s|^\([[:space:]]*\)mylibrary \"|\1$package_name \"|" "${package_name}_test.go"
  sed -i "s|github.com/prefeitura-rio/go-library-template|$module_path|g" "${package_name}_test.go"
  sed -i "s|package mylibrary|package $package_name|g" "$package_name.go"
  sed -i "s|Package mylibrary|Package $package_name|g" "$package_name.go"
  sed -i "s|package mylibrary_test|package ${package_name}_test|g" "${package_name}_test.go"
  sed -i "s|mylibrary\.|$package_name.|g" "${package_name}_test.go"
  sed -i "s|go-library-template|$package_name|g" devenv.nix
  sed -i "s|^module $template_module$|module $module_path|" go.mod
  ok "Project initialized"
}

initialize_project

step "Checking for Nix..."

if command -v nix &>/dev/null; then
  ok "Nix is already installed: $(nix --version)"
else
  step "Installing Nix via the installer recommended by devenv..."
  note "This will install Nix system-wide and may ask for your password."
  note "Source: https://devenv.sh/getting-started/"
  curl -sSfL https://artifacts.nixos.org/nix-installer | sh -s -- install

  if [ -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
    . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
  elif [ -e "$HOME/.nix-profile/etc/profile.d/nix.sh" ]; then
    . "$HOME/.nix-profile/etc/profile.d/nix.sh"
  fi

  ok "Nix installed: $(nix --version)"
fi

step "Checking for devenv..."

if command -v devenv &>/dev/null; then
  ok "devenv is already installed: $(devenv version)"
else
  step "Installing devenv via nix profile..."
  mkdir -p "$HOME/.config/nix"
  if ! grep -q "experimental-features" "$HOME/.config/nix/nix.conf" 2>/dev/null; then
    echo "experimental-features = nix-command flakes" >> "$HOME/.config/nix/nix.conf"
    ok "Enabled nix-command and flakes in ~/.config/nix/nix.conf"
  fi

  nix profile install nixpkgs#devenv
  ok "devenv installed: $(devenv version)"
fi

step "Setting up devenv shell hook for auto-activation..."

SHELL_NAME="$(basename "${SHELL:-bash}")"

case "$SHELL_NAME" in
  bash)
    HOOK_SNIPPET='eval "$(devenv hook bash)"'
    HOOK_FILE="$HOME/.bashrc"
    ;;
  zsh)
    HOOK_SNIPPET='eval "$(devenv hook zsh)"'
    HOOK_FILE="$HOME/.zshrc"
    ;;
  fish | nu)
    ok "devenv hook is loaded automatically for $SHELL_NAME — nothing to do."
    HOOK_SNIPPET=""
    HOOK_FILE=""
    ;;
  *)
    HOOK_SNIPPET=""
    HOOK_FILE=""
    ;;
esac

if [ -n "$HOOK_FILE" ]; then
  if grep -q 'devenv hook' "$HOOK_FILE" 2>/dev/null; then
    ok "devenv hook already present in $HOOK_FILE"
  else
    echo "$HOOK_SNIPPET" >> "$HOOK_FILE"
    ok "Added devenv hook to $HOOK_FILE"
  fi
elif [ -z "$HOOK_SNIPPET" ] && [ "$SHELL_NAME" != "fish" ] && [ "$SHELL_NAME" != "nu" ]; then
  note "Unknown shell '$SHELL_NAME'."
  note "Add the devenv hook manually: https://devenv.sh/auto-activation/"
fi

step "Trusting devenv project..."
devenv allow
ok "devenv project trusted"

echo ""
echo "============================================================"
echo " Bootstrap complete!"
echo "============================================================"
echo ""
echo " Open a new terminal. The environment activates automatically"
echo " when you navigate to this directory."
echo ""
