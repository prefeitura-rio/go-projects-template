#!/usr/bin/env bash

# Run with Bash, util-linux script, and the Go toolchain on Linux.
set -eu -o pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT

run_bootstrap() (
  cd -- "$1" || exit 1
  printf '%s\n' "$2" "$3" y |
    script --quiet --return --command 'bash ../initialize-project.sh' /dev/null
)

failed=0

# Usage: check_rejected <template> <project name> <module path> <expected error text>
# The bootstrap must refuse the module path before asking for confirmation and
# without touching any file of the template.
check_rejected() {
  local template="$1" name="$2" invalid="$3" expected="$4"
  local project status output

  project="$(mktemp -d "$tmp/project.XXXXXX")"
  cp -R "$root/$template/." "$project"
  status=0
  output="$(run_bootstrap "$project" "$name" "$invalid" 2>&1)" || status=$?
  if [[ "$status" != 1 || "$output" != *"$expected"* || "$output" == *"Apply these changes?"* ]]; then
    printf 'FAIL %s: expected rejection before confirmation for %s (exit %s)\n%s\n' \
      "$template" "$invalid" "$status" "$output" >&2
    failed=1
  fi
  if ! diff -qr "$root/$template" "$project"; then
    printf 'FAIL %s: files changed for %s\n' "$template" "$invalid" >&2
    failed=1
  fi
}

# Usage: check_accepted <template> <project name> <module path>
# The bootstrap must initialize the template and the result must build, vet and
# pass its tests with the Go toolchain.
check_accepted() {
  local template="$1" name="$2" valid="$3"
  local project

  project="$(mktemp -d "$tmp/project.XXXXXX")"
  cp -R "$root/$template/." "$project"
  run_bootstrap "$project" "$name" "$valid"
  (
    cd -- "$project"
    grep -Fxq "module $valid" go.mod
    go build ./...
    go vet ./...
    go test -count=1 -race ./...
  )
  printf 'PASS %s: built and tested %s\n' "$template" "$valid"
}

for template in api cli library; do
  case "$template" in
    api) name=qa-api; valid=example.com/qa.tools/api/v2 ;;
    cli) name=qacli; valid=example.com/qa/cli ;;
    library) name=qalib; valid=example.com/qa/library/v2 ;;
  esac

  # Exercise the initialization phase only, never the Nix/devenv installer.
  awk '{print} /^initialize_project$/ {found=1; exit} END {exit !found}' \
    "$root/$template/scripts/bootstrap.sh" > "$tmp/initialize-project.sh"

  # Go rejects a path element that ends with a dot.
  for invalid in "example.com/qa/$template." "example.com/qa./$template" "example.com./qa/$template"; do
    check_rejected "$template" "$name" "$invalid" "no path component may end with a dot"
  done

  # Go rejects the reserved Windows device names in any path element, whatever
  # the case, and also when a dot follows them (the part before the first dot counts).
  for invalid in \
    example.com/qa/aux example.com/qa/CON example.com/qa/Prn example.com/qa/nul \
    example.com/qa/com1 example.com/qa/COM9 example.com/qa/lpt1 example.com/qa/Lpt9 \
    example.com/qa/aux.v2 example.com/qa/nul.x \
    "example.com/nul/$template" "example.com/qa/aux/$template" "example.com/qa/$template/aux" \
    "aux.example.com/qa/$template" "con.com/$template"; do
    check_rejected "$template" "$name" "$invalid" "is reserved on Windows"
  done

  # Only the library is distributed by its module path (library/README.md), so
  # only its bootstrap refuses a path that Go does not accept as a dependency:
  # `go get` and `require` fail with "malformed module path" on these, although
  # the library itself builds.
  if [[ "$template" == library ]]; then
    # The first path element must be a host name with a dot.
    for invalid in myorg/qalib localhost/qalib github/prefeitura-rio/library; do
      check_rejected "$template" "$name" "$invalid" "must contain a dot"
    done

    # The first path element takes only lowercase letters, digits, dots and hyphens.
    for invalid in Example.com/qa/library EXAMPLE.COM/qa/library example.COM/qa/library; do
      check_rejected "$template" "$name" "$invalid" "cannot have uppercase letters"
    done

    # No path element can start with a dot.
    for invalid in example.com/.qa/library example.com/qa/.library example.com/qa/library/.x example.com/.git/library; do
      check_rejected "$template" "$name" "$invalid" "cannot start with a dot"
    done

    # The /vN suffix of a path is a major version of 2 or higher, with no leading zero and no dot.
    for invalid in \
      example.com/qa/library/v0 example.com/qa/library/v1 example.com/qa/library/v00 \
      example.com/qa/library/v01 example.com/qa/library/v02 example.com/qa/library/v2.1 \
      example.com/qa/library/v2.0.0 example.com/qa/library/v1.0 example.com/qa/library/v.1 \
      example.com/v0 example.com/v1; do
      check_rejected "$template" "$name" "$invalid" "is not a valid major version suffix"
    done

    # A path element that looks like a Windows short name (before its first dot, a tilde and digits).
    for invalid in example.com/qa/lib~1 example.com/qa/lib~12.x example.com/~1/library example.com/qa~1/library; do
      check_rejected "$template" "$name" "$invalid" "looks like a Windows short name"
    done
  fi

  if (( failed )); then
    continue
  fi

  check_accepted "$template" "$name" "$valid"
  # Names that only look like the reserved ones stay valid: com0, lpt0, com10,
  # lpt10, a reserved name inside a longer word, or after the first dot.
  check_accepted "$template" "$name" "example.com/qa/auxiliar/conta/com0/lpt0/com10/lpt10/aux-api/aux_/x.aux"
  if [[ "$template" == library ]]; then
    # Paths that only look like the ones the library refuses stay valid: a
    # hyphen and digits in the host, uppercase letters after the first element,
    # v0, v1 and dotted versions that are not the last element, a tilde without
    # digits after it or with them after the first dot, and a last element that
    # is v10 or just v, not a /v0, /v1 or dotted suffix.
    check_accepted "$template" "$name" "my-host1.example-site.com.br/qa/library"
    check_accepted "$template" "$name" "example.com/Qa/v1/v0/v01/v2.1/lib~/a~b1/foo.bar~1/libv2/v2x/v-2/v/x.v1/v10"
    check_accepted "$template" "$name" "example.com/qa/library/v"
  fi
  printf 'PASS %s: rejected invalid module paths without changes\n' "$template"
done

exit "$failed"
