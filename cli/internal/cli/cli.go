// Package cli implements the mycli command.
package cli

import (
	"errors"
	"flag"
	"fmt"
	"io"
)

// Process exit statuses, following the convention of the flag package: 2 for
// a usage error, 1 for any other failure.
const (
	exitFailure = 1
	exitUsage   = 2
)

// ErrUsage reports that the command line was invalid. Run has already written
// the problem and the usage to stderr when it returns an error that matches
// ErrUsage, so the caller must not print it again.
var ErrUsage = errors.New("invalid usage")

// Run executes the CLI with the given arguments.
//
// The output of the command goes to stdout. Asking for help (-h, -help or
// --help) prints the usage to stdout and succeeds. An invalid command line
// writes the message and the usage once to stderr and returns an error that
// matches ErrUsage.
func Run(args []string, stdout, stderr io.Writer) error {
	fs := flag.NewFlagSet("mycli", flag.ContinueOnError)
	// The flag package writes the message and the usage to a single writer
	// and returns flag.ErrHelp for -h, so Run reports them itself, each on
	// the right stream.
	fs.SetOutput(io.Discard)

	name := fs.String("name", "world", "name to greet")

	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			printUsage(stdout, fs)
			return nil
		}

		fmt.Fprintln(stderr, err)
		printUsage(stderr, fs)
		return fmt.Errorf("%w: %w", ErrUsage, err)
	}

	fmt.Fprintf(stdout, "hello, %s!\n", *name)
	return nil
}

// ExitCode returns the process exit status for the error returned by Run: 0
// for nil, 2 for a usage error and 1 for any other failure.
func ExitCode(err error) int {
	switch {
	case err == nil:
		return 0
	case errors.Is(err, ErrUsage):
		return exitUsage
	default:
		return exitFailure
	}
}

func printUsage(w io.Writer, fs *flag.FlagSet) {
	fmt.Fprintf(w, "Usage of %s:\n", fs.Name())
	fs.SetOutput(w)
	fs.PrintDefaults()
}
