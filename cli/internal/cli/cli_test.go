package cli_test

import (
	"bytes"
	"errors"
	"fmt"
	"strings"
	"testing"

	"github.com/prefeitura-rio/go-cli-template/internal/cli"
)

func TestRun_PrintsGreeting(t *testing.T) {
	var stdout, stderr bytes.Buffer

	if err := cli.Run([]string{"-name", "vitor"}, &stdout, &stderr); err != nil {
		t.Fatalf("Run returned error: %v", err)
	}

	if got := stdout.String(); !strings.Contains(got, "hello, vitor!") {
		t.Errorf("stdout %q does not contain greeting", got)
	}
	if got := stderr.String(); got != "" {
		t.Errorf("stderr = %q, want empty", got)
	}
}

func TestRun_UsesDefaultName(t *testing.T) {
	var stdout, stderr bytes.Buffer

	if err := cli.Run(nil, &stdout, &stderr); err != nil {
		t.Fatalf("Run returned error: %v", err)
	}

	if got := stdout.String(); !strings.Contains(got, "hello, world!") {
		t.Errorf("stdout %q does not contain default greeting", got)
	}
	if got := stderr.String(); got != "" {
		t.Errorf("stderr = %q, want empty", got)
	}
}

func TestRun_HelpPrintsUsageAndSucceeds(t *testing.T) {
	for _, arg := range []string{"-h", "-help", "--help"} {
		t.Run(arg, func(t *testing.T) {
			var stdout, stderr bytes.Buffer

			err := cli.Run([]string{arg}, &stdout, &stderr)
			if err != nil {
				t.Fatalf("Run returned error: %v", err)
			}
			if got := cli.ExitCode(err); got != 0 {
				t.Errorf("ExitCode = %d, want 0", got)
			}

			usage := stdout.String()
			if !strings.HasPrefix(usage, "Usage of ") {
				t.Errorf("stdout %q does not start with the usage header", usage)
			}
			if !strings.Contains(usage, "-name") {
				t.Errorf("stdout %q does not describe the -name flag", usage)
			}
			if strings.Contains(usage, "hello,") {
				t.Errorf("stdout %q ran the command instead of printing help", usage)
			}
			if got := stderr.String(); got != "" {
				t.Errorf("stderr = %q, want empty", got)
			}
		})
	}
}

func TestRun_InvalidFlagReportsOnceOnStderr(t *testing.T) {
	tests := []struct {
		name string
		args []string
		msg  string
	}{
		{name: "undefined flag", args: []string{"-x"}, msg: "flag provided but not defined: -x"},
		{name: "missing value", args: []string{"-name"}, msg: "flag needs an argument: -name"},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			var stdout, stderr bytes.Buffer

			err := cli.Run(tt.args, &stdout, &stderr)
			if !errors.Is(err, cli.ErrUsage) {
				t.Fatalf("Run error = %v, want it to match cli.ErrUsage", err)
			}
			if got := cli.ExitCode(err); got != 2 {
				t.Errorf("ExitCode = %d, want 2", got)
			}

			if got := stdout.String(); got != "" {
				t.Errorf("stdout = %q, want empty", got)
			}

			got := stderr.String()
			if n := strings.Count(got, tt.msg); n != 1 {
				t.Errorf("stderr %q has the message %d times, want once", got, n)
			}
			if !strings.Contains(got, "Usage of ") || !strings.Contains(got, "-name") {
				t.Errorf("stderr %q does not contain the usage", got)
			}
		})
	}
}

func TestExitCode(t *testing.T) {
	tests := []struct {
		name string
		err  error
		want int
	}{
		{name: "no error", err: nil, want: 0},
		{name: "usage error", err: cli.ErrUsage, want: 2},
		{name: "wrapped usage error", err: fmt.Errorf("parse: %w", cli.ErrUsage), want: 2},
		{name: "other error", err: errors.New("boom"), want: 1},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := cli.ExitCode(tt.err); got != tt.want {
				t.Errorf("ExitCode(%v) = %d, want %d", tt.err, got, tt.want)
			}
		})
	}
}
