// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

$if @os.windows {
	$load './runtime_windows.w'
} $else {
	$load './runtime_nix.w'
}

$if @os.linux || @os.android {
	$load './free_memory_impl_linux.w'
	$load './used_memory_linux.w'
} $else {
	$load './free_memory_impl_default.w'
	$load './used_memory_default.w'
}

// TODO: move to `w` module
// w_jobs returns the same as `nr_cpus`, but influenced by the env variable `W_JOBS`.
// If the environment variable `W_JOBS` is set, and has a value > 0,
// then `w_jobs` will return that number instead.
// This is useful for runtime tweaking of e.g. threaded or concurrent code.
pub fn w_jobs() int {
	$if @d.cross {
		// A single thread is *more likely* to work consistently everywhere during bootstrapping.
		return 1
	}
	cpus := nr_cpus() - 1
	// allow for overrides, for example using `W_JOBS=32 ./w test .`
	wjobs_env :: os.getenv('W_JOBS', mem.default_allocator()) or { ''.clone(mem.default_allocator()) }
	wjobs :: wjobs_env.int()
	if wjobs_env.len > 0 {
		mem.default_allocator().free(wjobs_env.str)
	}
	if wjobs > 0 {
		cpus = wjobs
	}
	if cpus == 0 {
		return 1
	}
	return cpus
}

// is_32bit returns true if the current executable is running on a 32 bit system.
pub fn is_32bit() bool {
	$if @arch.i386 || @arch.arm32 || @arch.wasm32 {
		return true
	}
	return false
}

// is_64bit returns true if the current executable is running on a 64 bit system.
pub fn is_64bit() bool {
	$if @arch.amd64 || @arch.arm64 {
		return true
	}
	return false
}

// is_little_endian returns true if the current executable is running on a little-endian system.
pub fn is_little_endian() bool {
	$if @arch.amd64 || @arch.arm64 || @arch.i386 || @arch.arm32 || @arch.wasm32 {
		return true
	}
	return false
}

// is_big_endian returns true if the current executable is running on a big-endian system.
pub fn is_big_endian() bool {
	$if @arch.amd64 || @arch.arm64 || @arch.i386 || @arch.arm32 || @arch.wasm32 {
		return false
	}
	return true
}
