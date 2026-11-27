// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import term
$import complete
$import term.message
$import w
$import w.build
$import w.cli
$import w.build.android.env

pub sub_commands :: [13]string{
	'doctor',
	'install',
	'remove',
	'list',
	'screenshot',
	'log',
	'emulator',
	'keystore',
	'sign',
	'verify',
	'plugin',
	'cache',
	'help',
} // sub commands of `wlang android`

// options_of returns `Options` of `inv`: defaults, then the flags in the order given.
pub fn options_of(inv &build.Invocation) !Options {
	opt := make_options(inv.allocator)
	build.set_options(inv, &opt.common)
	for v in build.app_values(inv, all_flags(inv.allocator))! {
		opt.set(v.name, v.value)!
	}
	return opt
}

// base_files returns the package base files `wlang` uses.
fn base_files(inv &build.Invocation) string {
	return default_base_files_path(inv.w_root, inv.allocator)
}

// AndroidBuild is the state of an Android app build, `build.Artifact.state`.
struct AndroidBuild {
	opt     Options
	host    env.Env
	ks      Keystore
	plugins Plugins
	native  CompileExtras // what plugins add to the native build
	extras  PackageExtras // what plugins add to the package
}

// android_app returns the state of `app`.
fn android_build(artifact &build.Artifact) &AndroidBuild {
	return &AndroidBuild(artifact.state)
}

// prepare_artifact returns the artifact of `inv` (`wlang -os android [-o build.apk|build.aab] [run] <input>`).
pub fn prepare_artifact(inv &build.Invocation) !build.Artifact {
	a := inv.allocator
	s := &AndroidBuild{
		opt:  options_of(inv)!
		host: env.detect(a)
	}
	opt := &s.opt
	host := &s.host
	if !check_essentials(host, inv.exe_name) {
		return error('Android development environment is not complete, see `${inv.exe_name} android doctor`'@error)
	}
	resolve(opt, host, inv.exe_name)!
	validate_input(opt.common.input)!
	opt.resolve_output()
	// Validate environment after options and input has been resolved
	validate_env(opt, host, inv.exe_name)!
	// Ensure the "VIP" fields are sat before launch
	opt.ensure_launch_fields()
	for p in known_problems(host, opt, inv.exe_name) {
		message.eprintln(.warning, p.message, details: p.fix)
	}
	s.ks = resolve_keystore(host, opt)!
	opt.verbose(2, 'Output will be signed with keystore at "${s.ks.path}"'@(a))
	s.plugins = load_plugins(inv, opt, []string{})!
	s.plugins.resolve(inv, opt)!
	s.extras = s.plugins.package_extras(inv, opt)!
	input_ext := opt.common.input.all_after_last('.', a)
	is_package_input := input_ext in ['apk', 'aab'] && os.is_file(opt.common.input, a)
	if is_package_input && opt.device_id == '' {
		return error('deploying "${opt.common.input}" needs a device, use `-device <id>` or `-device auto`'@error)
	}
	if opt.device_id != '' {
		// deploy and start the package on the device, like `wlang run`
		opt.common.run = true
	}
	w_archs := []string{@allocator: a}
	for arch in opt.common.archs {
		w_archs << abi_to_arch(arch)
	}
	return build.Artifact{
		inv:              inv
		opt:              &opt.common
		state:            s
		target_os:        w.c_os_android
		kind:             .shared
		output_name:      'lib${opt.lib_name}.so'@(a)
		archs:            opt.common.archs
		w_archs:          w_archs
		is_package_input: is_package_input
	}
}

// arch_builds returns the NDK toolchains and flags of the Android ABIs of `app`, with what the plugins add. Plugins
// found by import are only known after the program is transpiled.
fn arch_builds(artifact &build.Artifact, t &build.Transpiled) ![]build.ArchBuild {
	a := artifact.inv.allocator
	s := android_build(artifact)
	opt := &s.opt
	opt.uses_gfx = uses_module(t.modules, 'gfx')
	if s.plugins.add_imported(artifact.inv, opt, t.modules)! {
		s.plugins.resolve(artifact.inv, opt)!
	}
	s.native = s.plugins.native_extras(artifact.inv, &s.host, opt)!

	artifact.output_name = 'lib${opt.lib_name}.so'@(a)
	out := []build.ArchBuild{@allocator: a}
	for arch in t.archs {
		out << arch_build(&s.host, opt, arch, s.native)!
	}
	return out
}

// package_artifact packages the libraries `outputs` of the Android ABIs of `t` as an APK or AAB and returns its path.
fn package_artifact(artifact &build.Artifact, t &build.Transpiled, outputs []string) !string {
	a := artifact.inv.allocator
	s := android_build(artifact)
	opt := &s.opt
	libs_dir := lay_out_libs(opt, &s.native, t.archs, outputs)!
	s.extras = s.plugins.package_extras(artifact.inv, opt)!
	package(&s.host, opt, PackageOptions{
		base_files: base_files(artifact.inv)
		libs_dir:   libs_dir
		extras:     s.extras
		java_min_8: s.plugins.java_min_8
		keystore:   s.ks
	}) or {
		print_problems_in_output(err.msg(), opt, artifact.inv.exe_name, a)
		return error('Packaging did not succeed:\n${err.msg()}'@error)
	}
	if !opt.common.run {
		message.println(.notice, 'Use `${artifact.inv.exe_name} -os android run -device <id> ${os.real_path(opt.common.output, a)}` to deploy and run the package'@(a))
	}
	return opt.common.output
}

// run_artifact deploys the package `pkg` to the device of `-device` and run it.
fn run_artifact(artifact &build.Artifact, pkg string) ! {
	s := android_build(artifact)
	if s.opt.device_id == '' {
		return error('`run` needs a device, use `-device <id>` or `-device auto` (or set ANDROID_SERIAL)')
	}
	deploy_and_screenshot(&s.host, &s.opt, &s.extras, s.ks)!
}

// explain_error prints the known problems of the build error `msg`.
fn explain_error(artifact &build.Artifact, msg string) {
	print_problems_in_output(msg, &android_build(artifact).opt, artifact.inv.exe_name, artifact.inv.allocator)
}

// deploy_and_screenshot deploys the package of `opt` and takes a screenshot.
fn deploy_and_screenshot(host &env.Env, opt &Options, extras &PackageExtras, ks Keystore) ! {
	deploy_opt := make_deploy_options(opt, extras, ks)
	deploy(host, &deploy_opt) or {
		if opt.kill_adb {
			kill_adb(host)
		}
		return error('Deployment did not succeed: ${err.msg()}'@error)
	}
	screenshot(host,
		verbosity:      opt.common.verbosity
		device_id:      opt.device_id
		path:           opt.screenshot
		delay:          opt.screenshot_delay
		on_log:         opt.screenshot_on_log
		on_log_timeout: opt.screenshot_on_log_timeout
		log_filters:    deploy_opt.logcat_filters()
		allocator:      opt.allocator
	) or { return error('Screenshot did not succeed: ${err.msg()}'@error) }
	if opt.kill_adb {
		kill_adb(host)
	}
}

// validate_input checks `input` for use with the app builder.
pub fn validate_input(input string) ! {
	a := context.temp_allocator
	if input == '' {
		return error('no input given, use a W file, a directory with W files, an APK or an AAB')
	}
	is_file_input := input.ends_with('.w') || input.ends_with('.apk') || input.ends_with('.aab')
	if !(os.is_dir(input, a) || (is_file_input && os.is_file(input, a))) {
		return error('input should be a W file, an APK, AAB or a directory containing W sources, not "${input}"'@error)
	}
}

// platform_command runs `wlang android <sub command> [args]`.
pub fn platform_command(inv &build.Invocation, sub_command string, all_args []string) ! {
	a := inv.allocator
	inv_copy := *inv
	base_inv := &build.Invocation{
		...inv_copy
		extra_args: []string{}
	}
	opt := options_of(base_inv)!
	// app flags may come anywhere after the sub command (`install bundletool -verbosity 2`)
	args := take_app_flags(&opt, all_args)!
	host := env.detect(a)
	match sub_command {
		'doctor' {
			cmd_doctor(inv, &host, &opt, args)!
		}
		'install' {
			if args.len == 0 {
				return error('`${inv.exe_name} android install` needs a component, any of ${accepted_components}'@error)
			}
			if args[0] == 'extra' || args[0] == 'plugin' {
				return error('use `${inv.exe_name} android plugin install <git url|path>` to install plugins'@error)
			}
			install_components(&host, args.join(',', a), if opt.common.verbosity > 0 { opt.common.verbosity } else { 1 }, inv.exe_name)!
		}
		'remove' {
			if args.len == 0 {
				return error('`${inv.exe_name} android remove` needs a component'@error)
			}
			remove_components(&host, args.join(',', a), if opt.common.verbosity > 0 { opt.common.verbosity } else { 1 })!
		}
		'list' {
			cmd_list(inv, &host, &opt, args)!
		}
		'screenshot' {
			sub := app_args(inv, args)!
			if sub.rest.len != 1 {
				return error('usage: `${inv.exe_name} android screenshot [-device <id>] [-screenshot-delay <s>] <file.png|dir>`'@error)
			}
			for v in sub.values {
				opt.set(v.name, v.value)!
			}
			screenshot(&host,
				verbosity: if opt.common.verbosity > 0 { opt.common.verbosity } else { 1 }
				device_id: if opt.device_id != '' { opt.device_id } else { 'auto' }
				path:      sub.rest[0]
				delay:     opt.screenshot_delay
				allocator: a
			)!
		}
		'log' {
			sub := app_args(inv, args)!
			for v in sub.values {
				opt.set(v.name, v.value)!
			}
			resolve_device_only(&opt)
			device := ensure_device_id(&host, if opt.device_id != '' { opt.device_id } else { 'auto' }, opt.common.verbosity)!
			deploy_opt := DeployOptions{
				verbosity:  opt.common.verbosity
				log:        true
				log_raw:    opt.log_raw
				log_mode:   opt.log_mode
				log_tags:   opt.log_tags
				package_id: opt.common.app_id
				activity:   default_activity_class
				allocator:  a
			}
			log_step(&host, &deploy_opt, device)!
		}
		'emulator' {
			cmd_emulator(inv, &host, &opt, args)!
		}
		'keystore' {
			cmd_keystore(inv, &host, &opt, args)!
		}
		'sign' {
			cmd_sign(inv, &host, &opt, args)!
		}
		'verify' {
			if args.len != 1 {
				return error('usage: `${inv.exe_name} android verify <file.apk|file.aab>`'@error)
			}
			res := verify_file(args[0], a)!
			println(res.text(a))
		}
		'plugin' {
			cmd_plugin(inv, &opt, args)!
		}
		'cache' {
			if args.len == 0 || args[0] != 'clean' {
				return error('usage: `${inv.exe_name} android cache clean [-all]`'@error)
			}
			build.clean_cache(target([]build.CompiledInPlugin{}).cache_dirs, args.len > 1 && args[1] == '-all', a)!
			println('Cleaned the app build caches')
		}
		else {
			println(platform_usage(inv.exe_name, a))
		}
	}
}

// resolve_device_only sets the device of `opt` from `ANDROID_SERIAL` if none is given.
fn resolve_device_only(opt &Options) {
	if opt.device_id == '' {
		opt.device_id = os.getenv('ANDROID_SERIAL', opt.allocator) or { '' }
	}
}

// app_args parses `args` of a sub command as app flags followed by positional arguments.
fn app_args(inv &build.Invocation, args []string) !cli.Parsed {
	return cli.parse(args, all_flags(inv.allocator), program: inv.exe_name, allocator: inv.allocator)
}

// platform_usage returns the help of `wlang android`.
pub fn platform_usage(exe_name string, a mem.Allocator) string {
	lines := []string{@allocator: a}
	lines << 'Usage: ${exe_name} [flags] -os android [-o <app.apk|app.aab>] [run] <input> [app flags]'@(a)
	lines << '       ${exe_name} android [flags] [app flags] [run] <input>  (same as `-os android`)'@(a)
	lines << '       ${exe_name} android <sub command> [args]'@(a)
	lines << ''
	lines << 'Sub commands:'
	lines << '  doctor [-json] [-strict]          display useful info about your system (useful for bug reports)'
	lines << '  install <component[,...]>         install SDK components: ${accepted_components}'@(a)
	lines << '                                    e.g. `${exe_name} android install "platforms;android-35"`'@(a)
	lines << '  remove <component[,...]>          remove SDK components'
	lines << '  list ndks|apis|build-tools|devices|avds'
	lines << '  screenshot [-device <id>] <file.png|dir>'
	lines << '  log [-device <id>] [-log-raw] [-log-tag <tag>]'
	lines << '  emulator start -avd <name> [-wipe-data] [-visible] [-gpu <mode>] [-accel <mode>] | stop [<name>]'
	lines << '  keystore new <file> [-alias <alias>] [-dname <dname>] [-validity-years <n>] | show <file>'
	lines << '  sign [-keystore <file>] [-keystore-alias <alias>] [-min-sdk <n>] <file.apk|file.aab>'
	lines << '  verify <file.apk|file.aab>        check the signatures and print the signer certificate'
	lines << '  plugin list | install <git url|path> [-rev <rev>] | remove <name> | trust <name> | update <name>'
	lines << '  cache clean [-all]'
	return lines.join('\n', a)
}

// platform_completion returns the shell completion of `wlang android` sub commands.
pub fn platform_completion(a mem.Allocator) complete.Command {
	packages := complete.Arg{
		extensions: ['.apk', '.aab']
	}
	return complete.Command{
		name:     target_name
		commands: [
			complete.Command{name: 'doctor', help: 'display useful info about your system', flags: [complete.Flag{name: '-json'}, complete.Flag{name: '-strict'}]},
			complete.Command{name: 'install', help: 'install SDK components'},
			complete.Command{name: 'remove', help: 'remove SDK components'},
			complete.Command{name: 'list', help: 'list NDKs, API levels, build-tools, devices or AVDs', args: complete.Arg{words: ['ndks', 'apis', 'build-tools', 'devices', 'avds']}},
			complete.Command{name: 'screenshot', help: 'take a screenshot on a device', args: complete.Arg{extensions: ['.png']}},
			complete.Command{name: 'log', help: 'show the device log'},
			complete.Command{name: 'emulator', help: 'start or stop an emulator', args: complete.Arg{words: ['start', 'stop']}},
			complete.Command{name: 'keystore', help: 'make a new keystore or show one', args: complete.Arg{words: ['new', 'show'], files: true}},
			complete.Command{name: 'sign', help: 'sign a package', args: packages},
			complete.Command{name: 'verify', help: 'check the signatures of a package', args: packages},
			complete.Command{name: 'plugin', help: 'list, install, remove, trust or update plugins', args: complete.Arg{words: ['list', 'install', 'remove', 'trust', 'update']}},
			complete.Command{name: 'cache', help: 'clean the build caches', flags: [complete.Flag{name: '-all'}], args: complete.Arg{words: ['clean']}},
			complete.Command{name: 'help', help: 'show the help'},
		]
	}
}

// cmd_doctor prints the `doctor` report.
fn cmd_doctor(inv &build.Invocation, host &env.Env, opt &Options, args []string) ! {
	a := inv.allocator
	opt.resolve_output()
	resolve(opt, host, inv.exe_name) or { message.println(.notice, err.msg()) }
	opt.ensure_launch_fields()
	r := doctor_report(host, opt, DoctorInfo{
		exe_name:   inv.exe_name
		version:    inv.version
		exe_path:   inv.wlang
		w_root:     inv.w_root
		base_files: base_files(inv)
		args:       inv.args
		dot_w_file: inv.dot_w_file
		dot_w_args: inv.dot_w_args
	})
	plugins := load_plugins(inv, opt, []string{}) or {
		message.eprintln(.warning, 'could not load plugins: ${err.msg()}'@(a))
		Plugins{
			allocator: a
		}
	}
	plugins.doctor(inv, opt, &r)
	if '-json' in args {
		println(r.to_json(a))
	} else {
		print(r.text(a))
	}
	if '-strict' in args && r.has_errors() {
		return error('`doctor` found errors')
	}
}

// cmd_list prints NDK versions, API levels, build-tools versions, devices or AVDs.
fn cmd_list(inv &build.Invocation, host &env.Env, opt &Options, args []string) ! {
	a := inv.allocator
	what := if args.len > 0 { args[0] } else { '' }
	match what {
		'ndks' {
			if !host.ndk.is_found() {
				return error('No NDK could be found\nUse `${inv.exe_name} android doctor` to get more information.'@error)
			}
			for v in host.ndk.versions() {
				println(v)
			}
		}
		'apis' {
			if !host.sdk.is_found() {
				return error('No SDK could be found\nUse `${inv.exe_name} android doctor` to get more information.'@error)
			}
			for api in host.sdk.apis_available() {
				println(api)
			}
		}
		'build-tools' {
			if !host.sdk.is_found() {
				return error('No SDK could be found\nUse `${inv.exe_name} android doctor` to get more information.'@error)
			}
			for v in host.sdk.build_tools_available() {
				println(v)
			}
		}
		'devices' {
			devices := adb_device_list(host, opt.common.verbosity)!
			println('Device IDs:\n')
			println(devices.join('\n', a))
		}
		'avds' {
			for avd in list_avds(host)! {
				println(avd)
			}
		}
		else {
			return error('usage: `${inv.exe_name} android list ndks|apis|build-tools|devices|avds`'@error)
		}
	}
}

// cmd_emulator starts or stops an emulator.
fn cmd_emulator(inv &build.Invocation, host &env.Env, opt &Options, args []string) ! {
	a := inv.allocator
	if args.len == 0 || args[0] !in ['start', 'stop'] {
		return error('usage: `${inv.exe_name} android emulator start -avd <name> [...] | stop [<name>]`'@error)
	}
	if args[0] == 'stop' {
		name := if args.len > 1 { args[1] } else { 'emulator-5554' }
		stop_emulator(host, name, if opt.common.verbosity > 0 { opt.common.verbosity } else { 1 })!
		return
	}
	flags := [
		cli.Flag{name: 'avd', kind: .value, help: 'the AVD to start'},
		cli.Flag{name: 'port', kind: .value, help: 'console port, defines the adb name `emulator-<port>`'},
		cli.Flag{name: 'wipe-data', kind: .toggle, help: 'reset the user data image'},
		cli.Flag{name: 'visible', kind: .toggle, help: 'show the emulator window'},
		cli.Flag{name: 'gpu', kind: .value, help: 'GPU emulation mode'},
		cli.Flag{name: 'accel', kind: .value, help: 'acceleration mode'},
		cli.Flag{name: 'snapshot', kind: .value, help: 'snapshot to boot from and save to'},
		cli.Flag{name: 'verbosity', kind: .value, help: 'verbosity level (1-3)'},
	]
	p := cli.parse(args.slice_clone(1, args.len, a), flags, program: inv.exe_name, allocator: a)!
	emu_opt := EmulatorOptions{
		verbosity: if opt.common.verbosity > 0 { opt.common.verbosity } else { 1 }
		allocator: a
	}
	for v in p.values {
		match v.name {
			'avd' { emu_opt.avd = v.value }
			'port' { emu_opt.port = v.value.int() }
			'wipe-data' { emu_opt.wipe_data = true }
			'visible' { emu_opt.visible = true }
			'gpu' { emu_opt.gpu = v.value }
			'accel' { emu_opt.acceleration = v.value }
			'snapshot' { emu_opt.snapshot = v.value }
			'verbosity' { emu_opt.verbosity = v.value.int() }
			else {}
		}
	}
	em := start_emulator(host, emu_opt)!
	println('Emulator "${em.name}" booted, it keeps running after `${inv.exe_name}` exits. Stop it with `${inv.exe_name} android emulator stop ${em.name}`')
}

// cmd_keystore makes or shows keystores.
fn cmd_keystore(inv &build.Invocation, host &env.Env, opt &Options, args []string) ! {
	a := inv.allocator
	if args.len < 2 || args[0] !in ['new', 'show'] {
		return error('usage: `${inv.exe_name} android keystore new <file> [-alias <alias>] [-dname <dname>] [-validity-years <n>] | show <file>`'@error)
	}
	if args[0] == 'show' {
		show_keystore(args[1], a)!
		return
	}
	flags := [
		cli.Flag{name: 'alias', kind: .value, help: 'alias of the key'},
		cli.Flag{name: 'dname', kind: .value, help: 'distinguished name of the certificate'},
		cli.Flag{name: 'validity-years', kind: .value, help: 'validity of the certificate in years'},
	]
	p := cli.parse(args.slice_clone(2, args.len, a), flags, program: inv.exe_name, allocator: a)!
	key_alias := 'upload'
	dname := 'CN=,OU=,O=,L=,S=,C=US'
	years := 30
	for v in p.values {
		match v.name {
			'alias' { key_alias = v.value }
			'dname' { dname = v.value }
			'validity-years' { years = v.value.int() }
			else {}
		}
	}
	new_release_keystore(args[1], key_alias, dname, years, a)!
	println('Wrote keystore "${args[1]}" with key "${key_alias}". Keep it and its passwords safe, Google Play needs the same key for all updates.')
}

// cmd_sign signs an APK or AAB in place, the keystore password is asked for if it is not the debug keystore and
// `KEYSTORE_PASSWORD` is not set.
fn cmd_sign(inv &build.Invocation, host &env.Env, opt &Options, args []string) ! {
	a := inv.allocator
	sub := app_args(inv, args)!
	if sub.rest.len != 1 || !(sub.rest[0].ends_with('.apk') || sub.rest[0].ends_with('.aab')) {
		return error('usage: `${inv.exe_name} android sign [-keystore <file>] [-keystore-alias <alias>] [-min-sdk <n>] <file.apk|file.aab>`'@error)
	}
	for v in sub.values {
		opt.set(v.name, v.value)!
	}
	path := sub.rest[0]
	if !os.is_file(path, a) {
		return error('"${path}" is not a file'@error)
	}
	ks := resolve_keystore(host, opt)!
	password := os.getenv(keystore_password_env, a) or { '' }
	if !ks.is_debug() && password == '' {
		ks.password = term.read_password('Keystore password for "${ks.path}": '@(a), a)!
		ks.alias_password = os.getenv(keystore_alias_password_env, a) or { ks.password }
	}
	signer := load_signer(&ks, a)!
	signing := '${path}.signing'@(a)
	if path.ends_with('.aab') {
		sign_jar_file(path, signing, &signer, a)!
	} else {
		min_sdk := if opt.min_sdk > 0 { opt.min_sdk } else { default_min_sdk.int() }
		sign_apk_file(path, signing, &signer, min_sdk, a)!
	}
	os.mv(signing, path, a)!
	println('Signed "${path}" with key "${ks.alias}" of "${ks.path}"'@(a))
}

// uses_module returns `true` if `modules` has the module `name` (`modules/<name>/<name>.w`).
fn uses_module(modules []string, name string) bool {
	for m in modules {
		if m.ends_with('/${name}/${name}.w'@temp) || m.ends_with('\\${name}\\${name}.w'@temp) {
			return true
		}
	}
	return false
}

// cmd_plugin lists, installs, removes, updates and trusts plugins.
fn cmd_plugin(inv &build.Invocation, opt &Options, args []string) ! {
	a := inv.allocator
	what := if args.len > 0 { args[0] } else { 'list' }
	match what {
		'list' {
			records := build.installed_plugins(a)
			if records.len == 0 {
				println('No plugins installed (in "${build.plugins_dir(a)}")')
			}
			for r in records {
				println('${r.name}\t${r.source}@${r.rev}\t${r.path}')
			}
		}
		'install', 'update' {
			if args.len < 2 {
				return error('usage: `${inv.exe_name} android plugin ${what} <git url|path|name> [-rev <rev>]`'@error)
			}
			rev := if args.len > 3 && args[2] == '-rev' { args[3] } else { '' }
			build.install_plugin(args[1], rev, what == 'update', target_name, opt.common.verbosity, a)!
		}
		'remove' {
			if args.len < 2 {
				return error('usage: `${inv.exe_name} android plugin remove <name>`'@error)
			}
			build.remove_plugin(args[1], a)!
		}
		'trust' {
			if args.len < 2 {
				return error('usage: `${inv.exe_name} android plugin trust <name|path>`'@error)
			}
			build.trust_plugin(args[1], target_name, inv.w_root, a)!
			println('Trusted "${args[1]}" with its current content')
		}
		else {
			ps := load_plugins(inv, opt, []string{})!
			if !ps.command(inv, opt, what, args.slice_clone(1, args.len, a))! {
				return error('unknown plugin command "${what}", use list, install, update, remove or trust'@error)
			}
		}
	}
}

// take_app_flags sets the app flags in `args` on `opt` and returns the other arguments, in order.
fn take_app_flags(opt &Options, args []string) ![]string {
	a := opt.allocator
	flags := all_flags(a)
	rest := []string{@allocator: a}
	for i := 0; i < args.len; i++ {
		arg := args[i]
		f := cli.find(flags, arg, a) or {
			rest << arg
			continue
		}
		if !arg.starts_with('-') {
			rest << arg
			continue
		}
		value := ''
		if f.kind != .toggle {
			if i + 1 >= args.len {
				return error('flag `${arg}` needs a value'@error)
			}
			i++
			value = args[i]
		}
		opt.set(f.name, value)!
	}
	return rest
}
