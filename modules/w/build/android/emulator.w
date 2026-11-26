// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import term.message
$import time
$import w.build
$import w.build.android.env

pub struct EmulatorOptions {
	verbosity    int
	avd          string
	port         int = 5554 // defines the adb device name. E.g.: "emulator-5554"
	wipe_data    bool
	await_boot   bool = true // wait for the device to boot
	visible      bool // show emulator window on desktop
	metrics      bool // send metrics to Google... default NO
	snapshot     string // snapshot name, `-no-snapshot` if empty
	boot_anim    bool
	camera_front string = 'emulated'
	camera_back  string = 'emulated'
	gpu          string
	acceleration string
	allocator    mem.Allocator
}

pub struct Emulator {
	name    string // the adb device name, `emulator-<port>`
	port    int
	process &os.Process = nil
}

// list_avds returns the AVDs `emulator -list-avds` lists.
// NOTE: for Google reasons, this list can be different from `avdmanager list avd -c`...
// Locating a deterministic location of AVD's has, like so many other Android related things, become a mess.
// (`avdmanager` can put them in places that the `emulator` does not pickup on the *same* host etc...)
pub fn list_avds(host &env.Env) ![]string {
	a := host.allocator
	emulator := host.emulator()
	if emulator == '' {
		return error('Couldn\'t locate the `emulator` tool, run `wlang android install emulator`')
	}
	out := build.run_or_error([emulator, '-list-avds'], allocator: a)!
	avds := []string{@allocator: a}
	for line in out.split_into_lines(a) {
		name := line.trim_space(a)
		if name != '' && !name.contains(' ') {
			avds << name
		}
	}
	return avds
}

// free_emulator_port returns `port` or the next even port no running emulator uses.
fn free_emulator_port(host &env.Env, port int) int {
	a := host.allocator
	devices := device_list(host)
	p := port
	for 'emulator-${p}'@(a) in devices {
		p += 2
	}
	return p
}

// start_emulator starts a new emulator process.
// If `opt.await_boot` is `true`, it blocks until the emulator has fully booted.
pub fn start_emulator(host &env.Env, opt EmulatorOptions) !Emulator {
	a := __pick_allocator(opt.allocator, context.@allocator)
	emulator := host.emulator()
	if emulator == '' {
		return error('Couldn\'t locate the `emulator` tool, run `wlang android install emulator`')
	}
	if opt.avd == '' {
		return error('no AVD given (-avd <name>), available: ${list_avds(host) or { []string{} }}'@error)
	}
	avds := list_avds(host)!
	if opt.avd !in avds {
		return error('AVD "${opt.avd}" not found, available: ${avds}'@error)
	}
	port := free_emulator_port(host, opt.port)
	if port != opt.port {
		message.println(.notice, 'Port ${opt.port} is in use, using ${port}'@(a))
	}
	args := []string{@allocator: a}
	args << '-avd'
	args << opt.avd
	args << '-port'
	args << port.str()
	if opt.wipe_data {
		args << '-wipe-data'
	}
	if !opt.metrics {
		args << '-no-metrics'
	}
	if opt.snapshot == '' {
		args << '-no-snapshot'
	} else {
		args << '-snapshot'
		args << opt.snapshot
	}
	if !opt.visible {
		args << '-no-window'
	}
	if !opt.boot_anim {
		args << '-no-boot-anim'
	}
	if opt.gpu != '' {
		args << '-gpu'
		args << opt.gpu
	}
	if opt.acceleration != '' {
		args << '-accel'
		args << opt.acceleration
	}
	args << '-camera-front'
	args << opt.camera_front
	args << '-camera-back'
	args << opt.camera_back
	if opt.verbosity > 0 {
		println('Starting emulator...')
		cmd := [emulator]
		for arg in args {
			cmd << arg
		}
		build.print_command(cmd, opt.verbosity, []string{})
	}
	p := os.new_process(emulator, a)
	p.set_args(args)
	p.set_redirect_stdio()
	p.run()
	em := Emulator{
		name:    'emulator-${port}'@(a)
		port:    port
		process: p
	}
	if opt.await_boot {
		wait_for_boot(host, &em, opt.verbosity)!
	}
	return em
}

// wait_for_boot blocks execution and waits for the emulator to boot. It fails if the emulator process exits.
// NOTE: this feature is unique to emulator devices.
pub fn wait_for_boot(host &env.Env, em &Emulator, verbosity int) ! {
	a := host.allocator
	if verbosity > 1 {
		println('Waiting for emulator to be fully booted...')
	}
	for {
		if em.process != nil && !em.process.is_alive() {
			out := em.process.stdout_slurp(a)
			errs := em.process.stderr_slurp(a)
			return error('the emulator exited before it booted:\n${out}${errs}'@error)
		}
		res := build.run([host.adb(), '-s', em.name, 'shell', 'getprop', 'sys.boot_completed'],
			timeout_ms: 10000
			allocator:  a
		)
		if res.exit_code == 0 && res.output.trim_space(a) == '1' {
			break
		}
		time.sleep(1000 * time.millisecond)
	}
}

// stop stops the emulator, gracefully with SIGTERM first.
pub fn (em &Emulator) stop(verbosity int) {
	if verbosity > 0 {
		println('Stopping emulator...')
	}
	if em.process == nil {
		return
	}
	if em.process.is_alive() {
		em.process.signal_term()
		if !em.process.wait_timeout(30000) {
			em.process.signal_kill()
			em.process.wait()
		}
	}
	em.process.close()
	if verbosity > 0 {
		println('Emulator is now stopped')
	}
}

// stop_emulator stops the emulator running as adb device `name` (`adb emu kill`).
pub fn stop_emulator(host &env.Env, name string, verbosity int) ! {
	build.run_or_error([host.adb(), '-s', name, 'emu', 'kill'], verbosity: verbosity, allocator: host.allocator)!
}
