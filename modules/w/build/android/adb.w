// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w.build
$import w.build.android.env

// adb_device_list returns a list of Android devices available on the system.
pub fn adb_device_list(host &env.Env, verbosity int) ![]string {
	a := host.allocator
	adb := host.adb()
	if adb == '' {
		return error('Couldn\'t locate "adb". Please make sure it\'s installed.')
	}
	output := build.run_or_error([adb, 'devices', '-l'], verbosity: verbosity, timeout_ms: 30000, allocator: a)!
	devices := []string{@allocator: a}
	for device in output.split_into_lines(a) {
		if !device.contains(' model:') {
			continue
		}
		devices << device.all_before(' ', a)
	}
	return devices
}

// device_list returns a list of connected Android devices, empty on errors.
pub fn device_list(host &env.Env) []string {
	return adb_device_list(host, 0) or { []string{@allocator: host.allocator} }
}
