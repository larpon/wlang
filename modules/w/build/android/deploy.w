// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import term.message
$import time
$import w.build
$import w.build.android.env

libc :: $system_library 'libc'
$c libc {
	#include <signal.h>
}

fn c_signal(sig int, handler &void) &void $foreign libc 'signal'

c_sigint :: 2 // SIGINT, the same value on all hosts
kill_adb_path := '' // `adb` killed on Ctrl+C if `-kill-adb`/`W_ANDROID_KILL_ADB` is set

// The input of `deploy`
pub struct DeployOptions {
	verbosity   int
	format      string = 'apk' // `apk` or `aab`
	keystore    Keystore
	work_dir    string
	device_id   string
	log         bool
	log_raw     bool
	log_clear   bool
	log_mode    string // `tags` or `pid`
	log_tags    []string
	deploy_file string
	package_id  string
	activity    string // fully qualified activity class, the run id is `package_id/activity`
	run         bool
	kill_adb    bool // kill adb after use
	is_debug    bool
	allocator   mem.Allocator
}

// verbose prints `msg` to STDOUT if `DeployOptions.verbosity` level is >= `verbosity_level`.
pub fn (d &DeployOptions) verbose(verbosity_level int, msg string) {
	if d.verbosity >= verbosity_level {
		println(msg)
	}
}

// run_id returns the component name for `am start -n`.
pub fn (d &DeployOptions) run_id() string {
	return '${d.package_id}/${d.activity}'@(d.allocator)
}

// make_deploy_options returns the `DeployOptions` of `opt`.
pub fn make_deploy_options(opt &Options, extras &PackageExtras, ks Keystore) DeployOptions {
	a := opt.allocator
	log_tags := []string{@allocator: a}
	for t in opt.log_tags {
		log_tags << t
	}
	if opt.lib_name !in log_tags {
		log_tags << opt.lib_name
	}
	return DeployOptions{
		verbosity:   opt.common.verbosity
		format:      opt.package_format
		keystore:    ks
		work_dir:    opt.common.work_dir
		device_id:   opt.device_id
		log:         opt.log || opt.log_raw
		log_raw:     opt.log_raw
		log_clear:   opt.log_clear
		log_mode:    opt.log_mode
		log_tags:    log_tags
		deploy_file: opt.common.output
		package_id:  opt.common.app_id
		activity:    activity_class(opt, extras)
		run:         opt.common.run
		kill_adb:    opt.kill_adb
		is_debug:    !opt.common.is_prod
		allocator:   a
	}
}

// logcat_filters returns the `adb logcat` filter arguments of `d`.
fn (d &DeployOptions) logcat_filters() []string {
	a := d.allocator
	filters := []string{@allocator: a}
	// Only filter output in "normal" log mode
	if d.log_raw {
		return filters
	}
	// Include caller log tags
	for log_tag in d.log_tags {
		filters << if log_tag.contains(':') { log_tag } else { '${log_tag}:V'@(a) }
	}
	filters << 'W:V'
	filters << '${os.file_name(d.activity.replace('.', '/', a), a)}:V'@(a)
	// 'System.out:D', 'System.err:D' are used by many other Android libs - so they're noisy
	filters << '*:S'
	return filters
}

// ensure_device_id returns `id` if that device is available and connected.
// If `'auto'` is passed as `id` ensure_device_id returns the first available device.
pub fn ensure_device_id(host &env.Env, id string, verbosity int) !string {
	a := host.allocator
	devices := adb_device_list(host, verbosity) or { return error('Couldn\'t get list of devices: ${err.msg()}'@error) }
	if id == 'auto' {
		if devices.len == 0 {
			return error('Couldn\'t find any connected devices.\nYou need to enable debugging on your device: https://developer.android.com/studio/command-line/adb#Enabling')
		}
		return devices[0]
	}
	// Do this check in case the device was *not* auto-detected
	if id !in devices {
		return error('Couldn\'t connect to device "${id}". Available devices: ${devices}\nYou need to enable debugging on your device: https://developer.android.com/studio/command-line/adb#Enabling'@error)
	}
	return id.clone(a)
}

// deploy installs the package of `deploy_opt` on the device and runs it if `deploy_opt.run` is set.
pub fn deploy(host &env.Env, deploy_opt &DeployOptions) ! {
	a := deploy_opt.allocator
	adb := host.adb()
	if adb == '' {
		return error('Couldn\'t locate "adb". Please make sure it\'s installed.')
	}
	device_id := ensure_device_id(host, deploy_opt.device_id, deploy_opt.verbosity)!
	deploy_opt.verbose(1, 'Deploying ${deploy_opt.format} package to "${device_id}"'@(a))
	if deploy_opt.kill_adb {
		kill_adb_path = adb.clone(mem.default_allocator())
		c_signal(c_sigint, &void(kill_adb_on_signal))
	}
	if deploy_opt.format == 'aab' {
		install_aab(host, deploy_opt, device_id)!
	} else {
		build.run_or_error([adb, '-s', device_id, 'install', '-r', deploy_opt.deploy_file],
			verbosity: deploy_opt.verbosity
			allocator: a
		) or {
			po := &Options{
				common:    build.Options{
					app_id: deploy_opt.package_id
				}
				allocator: a
			}
			print_problems_in_output(err.msg(), po, 'wlang', a)
			return err
		}
	}
	// Clearing the logs should be done *after* install so there is actually
	// something in the logs to clear - otherwise the clear command might fail,
	// presumably because of low log activity. It seem to happen more often on
	// devices with low log activity (like the slim `aosp_atd` emulator images).
	if deploy_opt.log_clear || (deploy_opt.run && deploy_opt.log) {
		// Give adb/Android/connection time to settle... *sigh*
		time.sleep(150 * time.millisecond)
		deploy_opt.verbose(1, 'Clearing log buffer on device "${device_id}"...'@(a))
		build.run_or_error([adb, '-s', device_id, 'logcat', '-c'], verbosity: deploy_opt.verbosity, allocator: a)!
	}
	// Give adb/Android/connection time to settle... *sigh*
	time.sleep(150 * time.millisecond)
	if deploy_opt.run {
		deploy_opt.verbose(1, 'Running "${deploy_opt.run_id()}" on "${device_id}"...'@(a))
		build.run_or_error([adb, '-s', device_id, 'shell', 'am', 'start', '-n', deploy_opt.run_id()],
			verbosity: deploy_opt.verbosity
			allocator: a
		)!
	}
	if deploy_opt.log {
		log_step(host, deploy_opt, device_id)!
	}
	if detect_and_report_crashes(host, deploy_opt, device_id)! {
		message.println(.notice, 'You can clear all logs by running:\n"${adb} -s ${device_id} logcat -c"'@(a))
	}
	deploy_opt.verbose(1, 'Deployed to ${device_id} successfully'@(a))
}

// install_aab builds the APKs of the bundle with `bundletool` and installs them on `device_id`.
fn install_aab(host &env.Env, deploy_opt &DeployOptions, device_id string) ! {
	a := deploy_opt.allocator
	bundletool := host.bundletool()
	if bundletool == '' {
		return error('The tool `bundletool` is needed for AAB deployment, run `wlang android install bundletool`')
	}
	deploy_opt.verbose(1, 'Building APKs from "${deploy_opt.deploy_file}"...'@(a))
	apks_path := os.join_path_single(deploy_opt.work_dir, '${os.file_name(deploy_opt.deploy_file, a).all_before_last('.', a)}.apks'@(a), a)
	os.rm(apks_path, a) or {}
	// bundletool has no `env:` password source, the passwords are written to a file only the user can read
	pass_file := os.join_path_single(deploy_opt.work_dir, 'ks.pass', a)
	key_pass_file := os.join_path_single(deploy_opt.work_dir, 'key.pass', a)
	os.write_file(pass_file, deploy_opt.keystore.password, a)!
	os.write_file(key_pass_file, deploy_opt.keystore.alias_password, a)!
	os.chmod(pass_file, 0o600) or {}
	os.chmod(key_pass_file, 0o600) or {}
	defer {
		os.rm(pass_file, a) or {}
		os.rm(key_pass_file, a) or {}
	}
	java := host.jdk.java_exe()
	// java -jar bundletool.jar build-apks --bundle=/MyApp/my_app.aab --output=/MyApp/my_app.apks --ks=... --ks-pass=file:... --ks-key-alias=... --key-pass=file:...
	build.run_or_error([
		java,
		'-jar',
		bundletool,
		'build-apks',
		'--bundle=${deploy_opt.deploy_file}'@(a),
		'--output=${apks_path}'@(a),
		'--ks=${deploy_opt.keystore.path}'@(a),
		'--ks-pass=file:${pass_file}'@(a),
		'--ks-key-alias=${deploy_opt.keystore.alias}'@(a),
		'--key-pass=file:${key_pass_file}'@(a),
	], env: host.jdk.java_env(), verbosity: deploy_opt.verbosity, allocator: a)!

	// java -jar bundletool.jar install-apks --apks=/MyApp/my_app.apks
	build.run_or_error([java, '-jar', bundletool, 'install-apks', '--device-id', device_id, '--apks=${apks_path}'@(a)], env: install_env(host), verbosity: deploy_opt.verbosity, allocator: a)!
}

// install_env returns `env` with `adb` in `PATH`, `bundletool install-apks` runs it.
fn install_env(host &env.Env) #[string]string {
	a := host.allocator
	tool_env := host.jdk.java_env()
	sep := $if @os.windows { ';' } $else { ':' }
	path := tool_env['PATH'] or { os.getenv('PATH', a) or { '' } }
	tool_env['PATH'] = '${os.dir(host.adb(), a)}${sep}${path}'@(a)
	return tool_env
}

// detect_and_report_crashes dumps the crash buffer of the device if it has entries and returns `true` then.
fn detect_and_report_crashes(host &env.Env, deploy_opt &DeployOptions, device_id string) !bool {
	a := deploy_opt.allocator
	time.sleep(150 * time.millisecond)
	crash_log := build.run_or_error([host.adb(), '-s', device_id, 'logcat', '--buffer=crash', '-d'],
		verbosity: deploy_opt.verbosity
		allocator: a
	)!
	if crash_log.count('\n') > 3 {
		message.println(.notice, 'It looks like your app might have crashed. Dumping crash buffer...', details: crash_log)
		message.println(.notice, 'The above crash log(s) may be old and/or unrelated to this run')
		message.println(.notice, 'Use `-log-clear` to clear the device logs prior to installs and app launches')
		po := &Options{
			common:    build.Options{
				app_id: deploy_opt.package_id
			}
			allocator: a
		}
		print_problems_in_output(crash_log, po, 'wlang', a)
		return true
	}
	return false
}

// log_step streams the device log until Ctrl+C or a crash.
fn log_step(host &env.Env, deploy_opt &DeployOptions, device_id string) ! {
	a := deploy_opt.allocator
	deploy_opt.verbose(1, 'Showing log output from device "${device_id}"'@(a))
	println('Ctrl+C to cancel logging')
	args := []string{@allocator: a}
	args << host.adb()
	args << '-s'
	args << device_id
	args << 'logcat'
	pid := if deploy_opt.log_mode == 'pid' { app_pid(host, deploy_opt, device_id) } else { '' }
	if pid != '' {
		// `--pid` (API 24+) shows all output of the app's process and nothing else
		args << '--pid=${pid}'@(a)
	} else {
		for f in deploy_opt.logcat_filters() {
			args << f
		}
	}
	build.print_command(args, deploy_opt.verbosity, []string{})
	p := os.new_process(args[0], a)
	p.set_args(args.slice_clone(1, args.len, a))
	p.set_redirect_stdio()
	p.run()
	for p.is_alive() {
		s := p.pipe_read(.stdout, a) or {
			time.sleep(10 * time.millisecond)
			continue
		}
		print(s)
		if s.contains('beginning of crash') {
			break
		}
	}
	p.signal_kill()
	p.wait()
	p.close()
}

// app_pid returns the process id of the app on `device_id`, or an empty string if it is not running or the device
// has no `pidof` (API < 24).
fn app_pid(host &env.Env, deploy_opt &DeployOptions, device_id string) string {
	a := deploy_opt.allocator
	for _ in 0..20 {
		res := build.run([host.adb(), '-s', device_id, 'shell', 'pidof', '-s', deploy_opt.package_id], allocator: a)
		pid := res.output.trim_space(a)
		if res.exit_code == 0 && pid.is_int() {
			return pid
		}
		time.sleep(100 * time.millisecond)
	}
	message.println(.notice, 'Could not get the process id of "${deploy_opt.package_id}", using log tag filters'@(a))
	return ''
}

// kill_adb will try to kill the `adb` process. vab used `killall adb` on all hosts, `adb kill-server` works on all.
pub fn kill_adb(host &env.Env) {
	adb := host.adb()
	if adb == '' {
		return
	}
	println('Killing adb ...')
	build.run([adb, 'kill-server'], allocator: host.allocator)
}

// adb_log_dump returns the log output by running `adb -s <device id> logcat -d`.
pub fn adb_log_dump(host &env.Env, device_id string, verbosity int) !string {
	time.sleep(150 * time.millisecond)
	return build.run_or_error([host.adb(), '-s', device_id, 'logcat', '-d'], verbosity: verbosity, allocator: host.allocator)
}

// kill_adb_on_signal kills `adb` and exits, it is the SIGINT handler of a deploy with `W_ANDROID_KILL_ADB` set.
fn kill_adb_on_signal(signum int) {
	message.println(.notice, 'Killing adb on signal ${signum}'@temp)
	if kill_adb_path != '' {
		build.run([kill_adb_path, 'kill-server'])
	}
	exit(128 + signum)
}
