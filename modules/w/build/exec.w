// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

@[params]
pub struct RunConfig {
	work_dir   string // start in this directory, use current directory if empty
	env        #[string]string // ENV vars added to (or replacing in) environment of the child processes
	stdin      string // written ASAP to child's STDIN
	timeout_ms int // kill child after this long, no timeout if <= 0
	verbosity  int // print the command at verbosity > 1, see `print_command`
	mask       []string // values replaced by `***` when the command is printed (passwords)
	allocator  mem.Allocator
}

pub alias Output = os.RunResult

// run runs `args` using `os.run` and return the result.
pub fn run(args []string, config RunConfig) Output {
	print_command(args, config.verbosity, config.mask)
	return os.run(args,
		work_dir:   config.work_dir
		env:        config.env
		stdin:      config.stdin
		timeout_ms: config.timeout_ms
		allocator:  config.allocator
	)
}

// run_or_error returns the output of `run(args, config)`, or an error if exit code was != 0.
pub fn run_or_error(args []string, config RunConfig) !string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	res := run(args, config)
	if res.timed_out {
		return error('`${command_line(args, config.mask, a)}` timed out after ${config.timeout_ms} ms:\n${res.output}'@error)
	}
	if res.exit_code != 0 {
		return error('`${command_line(args, config.mask, a)}` failed with exit code ${res.exit_code}:\n${res.output}'@error)
	}
	return res.output
}

// print_command prints information about `args` at certain `verbosity` levels.
// Values in `mask` are printed as `***`.
pub fn print_command(args []string, verbosity int, mask []string) {
	if args.len > 0 && verbosity > 1 {
		a :: context.temp_allocator
		cmd_short :: os.file_name(args[0], a)
		println('Running ${cmd_short} From: ${os.getwd(a)}'@temp)
		if verbosity > 2 {
			println(command_line(args, mask, a))
		}
	}
}

// command_line returns `args` as one line a shell can run, with values in `mask` replaced by `***`.
pub fn command_line(args []string, mask []string, a mem.Allocator) string {
	parts := []string{cap: args.len, @allocator: a}
	for arg in args {
		if arg in mask {
			parts << '***'
			continue
		}
		parts << quote_arg(arg, a)
	}
	return parts.join(' ', a)
}

// quote_arg returns `arg` quoted for a shell if it contains characters a shell treats specially.
fn quote_arg(arg string, a mem.Allocator) string {
	if arg == '' {
		return "''"
	}
	needs_quotes := false
	for c in arg {
		if !(c.is_letter() || c.is_digit() || c in [`-`, `_`, `.`, `/`, `=`, `:`, `,`, `+`, `@`, `%`]) {
			needs_quotes = true
			break
		}
	}
	if !needs_quotes {
		return arg
	}
	$if @os.windows {
		return '"${arg.replace('"', '\\"', a)}"'@(a)
	} $else {
		return "'${arg.replace("'", "'\\''", a)}'"@(a)
	}
}
