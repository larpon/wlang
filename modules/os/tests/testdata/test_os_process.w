$import os
$import time

enum Target {
	both
	stderr
	stdout
	alternate
}

fn s2target(s string) Target {
	return match s {
		'both' { Target.both }
		'stderr' { Target.stderr }
		'alternate' { Target.alternate }
		else { Target.stdout }
	}
}

struct Context {
	timeout_ms int
	period_ms  int
	exitcode   int
	target     Target
	omode      Target
	is_verbose bool
	show_wd    bool
	show_env   bool
}

fn (ctx &Context) println(s string) {
	if ctx.target == .alternate {
		ctx.omode = if ctx.omode == .stderr { Target.stdout } else { Target.stderr }
	}
	if ctx.target in [.both, .stdout] || ctx.omode == .stdout {
		println('stdout, ${s}'@temp)
	}
	if ctx.target in [.both, .stderr] || ctx.omode == .stderr {
		eprintln('stderr, ${s}'@temp)
	}
}

fn do_timeout(c &Context) {
	ctx := c
	time.sleep(i64(ctx.timeout_ms) * time.millisecond)
	exit(ctx.exitcode)
}

// Fetch option by param, e.g.
// args: ['v', '-d', 'aa']
// param: '-d'
// def: ''
// ret: 'aa'
// NOTE: V's `os.cmdline.option`
fn option(args []string, param string, def string) string {
	found := false
	for _, arg in args {
		if found {
			return arg
		} else if param == arg {
			found = true
		}
	}
	return def
}

fn main() {
	// NOTE: V's `unbuffer_stdout()` is not needed, W's `println` and `eprintln` are not buffered
	ctx := Context{}
	all_args := arguments()
	args := []string{}
	for i := 1; i < all_args.len; i++ {
		args << all_args[i]
	}
	if '-h' in args || '--help' in args {
		println("Usage:
	test_os_process [-v] [-h] [-target stderr/stdout/both/alternate] [-show_wd] [-show_env] [-exitcode 0] [-timeout_ms 200] [-period_ms 50]
		Prints lines periodically (-period_ms), to stdout/stderr (-target).
		After a while (-timeout_ms), exit with (-exitcode).
		This program is useful for platform independent testing
		of child process/standard input/output control.
		It is used in W's `os` module tests.
")
		return
	}
	ctx.is_verbose = '-v' in args
	ctx.show_wd = '-show_wd' in args
	ctx.show_env = '-show_env' in args
	ctx.target = s2target(option(args, '-target', 'both'))
	ctx.exitcode = option(args, '-exitcode', '0').int()
	ctx.timeout_ms = option(args, '-timeout_ms', '200').int()
	ctx.period_ms = option(args, '-period_ms', '50').int()
	if ctx.target == .alternate {
		ctx.omode = .stdout
	}
	if ctx.is_verbose {
		eprintln('> args: ${args} | context: ${ctx}')
	}
	if ctx.show_wd {
		ctx.println('WORK_DIR=${os.getwd()}')
	}
	if ctx.show_env {
		all := os.environ()
		for k, v in all {
			ctx.println('${k}=${v}'@temp)
		}
	}
	spawn do_timeout(&ctx)
	ctx.println('start')
	for i := 1; true; i++ {
		ctx.println('${i}'@temp)
		time.sleep(i64(ctx.period_ms) * time.millisecond)
	}
	ctx.println('done')
	time.sleep(100 * time.second)
}
