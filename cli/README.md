# Go CLI Template

A minimal, production-ready template for Go command-line tools. Copy the
contents of this directory into a new repository root and start building.

## Stack

| Concern | Choice |
|---|---|
| Language | Go 1.26 |
| Argument parsing | standard library `flag` (no framework) |
| Dev environment | devenv (Nix-based, reproducible) |
| Git hooks | `ripsecrets` + `no-commit-to-branch` + format/lint/strlint (pre-commit) + typecheck/test (pre-push) |
| Tests | `go test` (race detector enabled) |
| CI | GitHub Actions → `prefeitura-rio/actions/quality-gate@master` |

## Project structure

```
cmd/
└── mycli/
    └── main.go            # Entry point: os.Args, os.Stdout, os.Stderr, os.Exit
internal/
└── cli/
    ├── cli.go             # Run(args, stdout, stderr) — all command logic
    └── cli_test.go        # Tests using bytes.Buffer — no real IO
go.mod
devenv.nix
devenv.yaml
devenv.lock
scripts/bootstrap.sh
.github/workflows/quality-gate.yaml
```

## Why command logic lives in `internal/cli`

`cmd/mycli/main.go` is deliberately tiny. It only wires process-level
concerns to the rest of the program. All behaviour lives in `internal/cli`,
which exposes a single function:

```go
func Run(args []string, stdout, stderr io.Writer) error
```

This has two benefits:

- **Testability without subprocesses**: tests call `Run` directly with a
  `bytes.Buffer` per stream instead of building the binary and executing it.
  The test never opens a real process, socket, or terminal.
- **Main stays dumb**: exit codes, `os.Args`, `os.Stdout` and `os.Stderr` are
  the only concerns in `main`. Error handling is delegated back to the caller.

## Output streams and exit codes

`stdout` is for the output of the command; `stderr` is for diagnostics. The
exit codes follow the `flag` package (`0` for help, `2` for a usage error).
Unlike the default of `flag`, the usage requested with `-h` goes to `stdout`,
so `mycli -h | less` works:

| Invocation | stdout | stderr | Exit code |
|---|---|---|---|
| `mycli`, `mycli -name x` | the greeting | — | `0` |
| `mycli -h`, `-help`, `--help` | the usage | — | `0` |
| `mycli -x` (invalid flag or value) | — | the message, once, then the usage | `2` |
| any other error returned by `Run` | — | the error | `1` |

`Run` itself does not exit: it returns `nil` for success and help, an error
that matches `cli.ErrUsage` for an invalid command line (after writing the
message and the usage to `stderr`), or any other error. `main` prints the
errors that are not `cli.ErrUsage` and exits with `cli.ExitCode(err)`. When
you add commands, return plain errors for failures; for a usage mistake that
the `flag` package does not catch, write the message to `stderr` yourself and
return an error that wraps `cli.ErrUsage`.

## Why stdlib `flag` and not a framework

Popular CLI frameworks (cobra, urfave/cli) exist for a reason, but they pull
in dependencies and opinionated scaffolding. The template uses the standard
library `flag` package to keep the dependency surface at zero. This matches
the API template's "standard library `net/http`" decision.

If you need subcommands, autocompletion, or a rich help system, evaluate
adding `cobra` when your requirements demand it — not before.

## How to use

Copy this directory into a new, empty repository and run the bootstrap script:

```bash
cp -r go-projects-template/cli/. my-cli/
cd my-cli
bash scripts/bootstrap.sh
```

The script prompts for the command name and Go module path. It renames
`cmd/mycli/`, updates Go imports, updates the `FlagSet` name and doc comment,
installs the development environment, and trusts the project automatically.
Open a **new terminal** after the script finishes.

Verify everything works:

```bash
devenv tasks run app:typecheck
devenv tasks run app:test
```

## Running quality checks locally

devenv tasks wrap the same tools CI uses. Run them with `devenv tasks run`:

```bash
devenv tasks run app:format           # gofumpt + goimports (auto-fix)
devenv tasks run app:format:check     # gofumpt + goimports (check)
devenv tasks run app:lint             # golangci-lint --fix
devenv tasks run app:lint:check       # golangci-lint
devenv tasks run app:strlint           # ast-grep scan
devenv tasks run app:typecheck         # go vet + go build
devenv tasks run app:test              # go test -race
```

## Git Hooks

devenv automatically installs hooks when the environment is activated:

| Hook | Stage | Behaviour |
|---|---|---|
| `ripsecrets` | pre-commit | Scans for accidentally committed secrets |
| `no-commit-to-branch` | pre-commit | Blocks direct commits to `master` and `main` |
| `app-format` | pre-commit | Checks formatting (gofumpt + goimports); auto-fixes and re-stages, blocks commit |
| `app-lint` | pre-commit | Checks linting (golangci-lint); auto-fixes and re-stages, blocks commit |
| `app-strlint` | pre-commit | Structural lint (ast-grep); check-only, blocks commit |
| `app-typecheck` | pre-push | Runs `go vet` + `go build` |
| `app-test` | pre-push | Runs `go test -race` |

## CI pipeline

Five jobs run on every push and pull request to `main`:

```
format ──┐
lint   ──┤
strlint──┼──> test
typecheck┘
```

`format`, `lint`, `strlint`, and `typecheck` run in parallel. `test` runs only
after all four pass. `typecheck` runs `go vet ./...` and builds the command
binary with `go build`.
