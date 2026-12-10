package main

import (
	"errors"
	"fmt"
	"os"

	"github.com/prefeitura-rio/go-cli-template/internal/cli"
)

func main() {
	err := cli.Run(os.Args[1:], os.Stdout, os.Stderr)
	// Run already reported a usage error; print any other failure.
	if err != nil && !errors.Is(err, cli.ErrUsage) {
		fmt.Fprintln(os.Stderr, err)
	}
	os.Exit(cli.ExitCode(err))
}
