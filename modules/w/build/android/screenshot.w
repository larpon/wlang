// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import time
$import w.build
$import w.build.android.env

// ScreenshotOptions configure `screenshot`.
pub struct ScreenshotOptions {
	verbosity      int
	device_id      string
	path           string // /path/to/screenshot.png or /path/to/directory
	delay          f64 // delay this many seconds before taking the shot
	on_log         string // wait for this string in the device log before taking the shot
	on_log_timeout f64 // values <= 0 means no timeout
	log_filters    []string // logcat filters used while waiting for `on_log`
	allocator      mem.Allocator
}

enum ScreenshotLogExitReason {
	ok
	crash
	search_string_found
	timeout
}

// resolve_screenshot_output returns the output file of `input`: `input` if it ends in `.png`, a time stamped
// file in `input` if it is a directory.
fn resolve_screenshot_output(input string, a mem.Allocator) !string {
	if input.ends_with('.png') {
		return input
	}
	if os.is_dir(input, a) {
		stamp := time.now().format_ss_micro(a).replace_each([' ', '', '.', '', '-', '', ':', ''], a)
		return os.join_path_single(input, '${stamp}.png'@(a), a)
	}
	return error('screenshot output "${input}" should be a .png file or an existing directory'@error)
}

// adb_screenshot takes a screenshot of `device_id` and saves it to `out_file`. Currently only .png files are
// supported. vab used `adb exec-out screencap -p > file` (https://stackoverflow.com/a/37191719/1904615) through a
// shell, the output is read as bytes here, which is binary safe on all hosts.
pub fn adb_screenshot(host &env.Env, device_id string, out_file string, a mem.Allocator) ! {
	if !out_file.ends_with('.png') {
		return error('"${out_file}" is not a .png file'@error)
	}
	if os.exists(out_file, a) {
		return error('"${out_file}" already exists'@error)
	}
	p := os.new_process(host.adb(), a)
	p.set_args(['-s', device_id, 'exec-out', 'screencap', '-p'])
	p.set_redirect_stdio()
	p.run()
	data := p.stdout_slurp(a)
	p.wait()
	code := p.code
	p.close()
	if code != 0 || data.len == 0 {
		return error('taking a screenshot on "${device_id}" failed (exit code ${code})'@error)
	}
	os.mkdir_all(os.dir(out_file, a), allocator: a)!
	os.write_file(out_file, data, a)!
}

// screenshot takes a screenshot on a device and saves it on the host machine.
pub fn screenshot(host &env.Env, opt ScreenshotOptions) ! {
	a := __pick_allocator(opt.allocator, context.@allocator)
	if opt.path == '' {
		return
	}
	device_id := ensure_device_id(host, opt.device_id, opt.verbosity) or {
		return error('Screenshot requested, but no device has been set: ${err.msg()}'@error)
	}
	output := resolve_screenshot_output(opt.path, a)!
	if os.exists(output, a) {
		return error('Output file "${output}" already exists'@error)
	}
	if opt.delay > 0 {
		if opt.verbosity > 1 {
			println('Sleeping ${opt.delay} seconds before screenshot...')
		}
		time.sleep(i64(opt.delay * f64(time.second)))
	}
	if opt.on_log == '' {
		if opt.verbosity > 0 {
			println('Taking screenshot to "${output}"')
		}
		adb_screenshot(host, device_id, output, a)!
		return
	}
	screenshot_on_log_line(host, opt, device_id, output)!
}

// screenshot_on_log_line takes a screenshot when a specified string appears in the Android log output.
fn screenshot_on_log_line(host &env.Env, opt ScreenshotOptions, device_id string, output string) ! {
	a := __pick_allocator(opt.allocator, context.@allocator)
	enable_timeout := opt.on_log_timeout > 0
	args := []string{@allocator: a}
	args << host.adb()
	args << '-s'
	args << device_id
	args << 'logcat'
	args << '-d'
	for f in opt.log_filters {
		args << f
	}
	if opt.verbosity > 0 {
		println('Monitoring log output for "${opt.on_log}" on device "${device_id}"')
	}
	if !enable_timeout {
		println('Ctrl+C to exit in case the screenshot is never taken')
	} else if opt.verbosity > 1 {
		println('The screenshot attempt will timeout after ${opt.on_log_timeout} seconds')
	}
	build.print_command(args, opt.verbosity, []string{})
	exit_mode := ScreenshotLogExitReason.ok
	sw := time.new_stopwatch()
	for {
		log_lines := build.run_or_error(args, allocator: a) or {
			exit_mode = .crash
			break
		}
		if log_lines.contains('beginning of crash') {
			exit_mode = .crash
			break
		}
		if log_lines.contains(opt.on_log) {
			exit_mode = .search_string_found
			break
		}
		if enable_timeout && f64(sw.elapsed().milliseconds()) / 1000.0 >= opt.on_log_timeout {
			exit_mode = .timeout
			break
		}
		time.sleep(64 * time.millisecond)
	}
	match exit_mode {
		.ok, .search_string_found {
			if opt.verbosity > 0 {
				println('Taking screenshot to "${output}"')
			}
			adb_screenshot(host, device_id, output, a)!
		}
		.crash {
			return error('a crash was detected in the device log before "${opt.on_log}" appeared'@error)
		}
		.timeout {
			return error('"${opt.on_log}" did not appear in the device log within ${opt.on_log_timeout} seconds'@error)
		}
	}
}
