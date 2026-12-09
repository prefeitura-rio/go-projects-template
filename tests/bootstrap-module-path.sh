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
for template in api cli library; do
  case "$template" in
    api) name=qa-api; valid=example.com/qa.tools/api/v2 ;;
    cli) name=qacli; valid=example.com/qa/cli ;;
    library) name=qalib; valid=example.com/qa/library/v2 ;;
  esac

  # Exercise the initialization phase only, never the Nix/devenv installer.
  awk '{print} /^initialize_project$/ {found=1; exit} END {exit !found}' \
    "$root/$template/scripts/bootstrap.sh" > "$tmp/initialize-project.sh"

  for invalid in "example.com/qa/$template." "example.com/qa./$template" "example.com./qa/$template"; do
    project="$(mktemp -d "$tmp/project.XXXXXX")"
    cp -R "$root/$template/." "$project"
    status=0
    output="$(run_bootstrap "$project" "$name" "$invalid" 2>&1)" || status=$?
    if [[ "$status" != 1 || "$output" != *"no path component may end with a dot"* || "$output" == *"Apply these changes?"* ]]; then
      printf 'FAIL %s: expected rejection before confirmation for %s (exit %s)\n%s\n' \
        "$template" "$invalid" "$status" "$output" >&2
      failed=1
    fi
    if ! diff -qr "$root/$template" "$project"; then
      printf 'FAIL %s: files changed for %s\n' "$template" "$invalid" >&2
      failed=1
    fi
  done

  if (( failed )); then
    continue
  fi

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
  printf 'PASS %s: rejected trailing dots without changes; built and tested %s\n' "$template" "$valid"
done

exit "$failed"
