// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

ndk_21_default_general_flags :: [7]string{
	'-g',
	'-DANDROID',
	'-fdata-sections',
	'-ffunction-sections',
	'-funwind-tables',
	'-fstack-protector-strong',
	'-no-canonical-prefixes',
} // general flags the NDK (r21) build systems use
ndk_21_default_general_ld_flags :: [3]string{
	'-Wl,--exclude-libs,libgcc.a',
	'-Wl,--exclude-libs,libgcc_real.a',
	'-Wl,--exclude-libs,libatomic.a',
} // linker flags the NDK (r21) build systems use

ndk_supported_cpp_features :: [4]string{'rtti', 'exceptions', 'no-rtti', 'no-exceptions'} // `FlagConfig.cpp_features` values

// FlagConfig selects the flags `flags` returns.
@[params]
pub struct FlagConfig {
	pic                          bool = true
	debug                        bool = true // false = release
	platform_level               int = 21
	arch                         string
	neon                         bool
	arm_mode                     string = 'thumb' // or 'arm'
	lang                         CompilerLanguage = .c
	ld                           string = 'lld'
	stl                          string = 'c++_static' // or 'c++_shared' 'none' 'system'
	cpp_features                 []string = ['rtti', 'exceptions']
	allow_undefined_symbols      bool
	disable_format_string_checks bool
	allocator                    mem.Allocator
}

// Flags is the result of `flags`.
pub struct Flags {
	flags        []string // compiler flags
	ld_flags     []string // linker flags
	ld_flags_exe []string // extra linker flags for executables
}

// general_flags returns the general flags of the NDK build systems.
pub fn general_flags(a mem.Allocator) []string {
	out := []string{@allocator: a}
	for f in ndk_21_default_general_flags {
		out << f
	}
	return out
}

// flags returns the NDK's recommended compiler and linker flags for the given `config`.
pub fn flags(config FlagConfig) !Flags {
	a :: __pick_allocator(config.allocator, context.@allocator)
	return Flags{
		flags:        compiler_flags(config, a)!
		ld_flags:     linker_flags(config, a)!
		ld_flags_exe: ['-Wl,--gc-sections']
	}
}

// compiler_flags returns the NDK's recommended compiler flags for the given `cnf`.
fn compiler_flags(cnf FlagConfig, a mem.Allocator) ![]string {
	compile_flags := []string{@allocator: a}
	if cnf.lang == .cpp {
		match cnf.stl {
			'system' {
				compile_flags << '-stdlib=libstdc++'
			}
			'c++_static', 'c++_shared' {}
			'none' {
				compile_flags << '-nostdinc++'
			}
			else {
				return error('Invalid Android STL: ${cnf.stl}'@error)
			}
		}
		if cnf.stl.starts_with('c++_') && cnf.arch.starts_with('armeabi') {
			compile_flags << '-Wl,--exclude-libs,libunwind.a'
		}
		for cpp_feature in cnf.cpp_features {
			if cpp_feature !in ndk_supported_cpp_features {
				return error('Invalid Android C++ feature: ${cpp_feature}'@error)
			}
			compile_flags << '-f${cpp_feature}'@(a)
		}
	}
	if cnf.debug {
		compile_flags << '-O0'
		compile_flags << '-fno-limit-debug-info'
	} else { // Release
		if cnf.arch.starts_with('armeabi') && cnf.arm_mode == 'thumb' {
			compile_flags << '-Oz'
		} else {
			compile_flags << '-O2'
		}
		compile_flags << '-DNDEBUG'
	}
	if cnf.platform_level < 24 {
		compile_flags << '-mstackrealign'
	}
	compile_flags << '-D_FORTIFY_SOURCE=2'
	if cnf.arch.starts_with('armeabi') {
		compile_flags << '-march=armv7-a'
		match cnf.arm_mode {
			'thumb' {
				compile_flags << '-mthumb'
			}
			'arm' {}
			else {
				return error('Invalid Android ARM mode: ${cnf.arm_mode}'@error)
			}
		}
		if cnf.arch == 'armeabi-v7a' && !cnf.neon {
			compile_flags << '-mfpu=vfpv3-d16'
		}
	}
	if cnf.disable_format_string_checks {
		compile_flags << '-Wno-error=format-security'
	} else {
		compile_flags << '-Wformat'
		compile_flags << '-Werror=format-security'
	}
	if cnf.pic {
		compile_flags << '-fPIC'
	}
	return compile_flags
}

// linker_flags returns the NDK's recommended linker compile_flags for the given `cnf`.
fn linker_flags(cnf FlagConfig, a mem.Allocator) ![]string {
	ld_flags := []string{@allocator: a}
	for f in ndk_21_default_general_ld_flags {
		ld_flags << f
	}
	if cnf.ld == 'lld' {
		ld_flags << '-fuse-ld=lld'
		ld_flags << '-Wl,--build-id=sha1'
		if cnf.platform_level < 29 {
			ld_flags << '-Wl,--no-rosegment'
		}
	} else {
		ld_flags << '-Wl,--build-id'
	}
	ld_flags << '-Wl,--fatal-warnings'
	if cnf.lang == .cpp {
		match cnf.stl {
			'system' {
				if cnf.cpp_features.len == 0 {
					ld_flags << '-lc++abi'
					if cnf.platform_level < 21 {
						ld_flags << '-landroid_support'
					}
				}
			}
			'c++_static' {
				ld_flags << '-static-libstdc++'
			}
			'c++_shared' {}
			'none' {
				ld_flags << '-nostdlib++'
			}
			else {
				return error('Invalid Android STL: ${cnf.stl}'@error)
			}
		}
	}
	ld_flags << '-latomic'
	ld_flags << '-lm'
	if !cnf.allow_undefined_symbols {
		ld_flags << '-Wl,--no-undefined'
	}
	ld_flags << '-Qunused-arguments'
	return ld_flags
}
