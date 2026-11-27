// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import semver
$import term.message
$import w.build
$import w.build.android as build_android
$import w.doctor

default_sdl_version :: '3.4.18' // SDL3 version built if `-plugin-arg sdl:version=<version>` is not given

sdl_releases :: [
	// `<version> <SHA-256 of SDL3-<version>.zip>` of the SDL3 source releases the plugin can build
	'3.4.20 9850235fa6c9e99631dbe6f30dd620e4fba2e9c879b551a8c479e505e9e3f617',
	'3.4.18 9cd42377704398796071b8597cd7e21da254a43bad98c4199739647adc13fa6f',
	'3.4.16 5f399fdfbc040169ef4418a3cb99ccc5a0641681f7ccc1da66eeec3c97fa4076',
	'3.4.14 b07ef7b5431cea0cb2ea9613e2d8410f9ef37f5627f82f1733086cb00aa2b4b4',
	'3.4.12 3d4de8967a49c0451e775a0c1e9022092c19fdef41ba38a83fcf031c5a6496e2',
	'3.4.10 be8dafef3ecc956e736cfd1c242c10737f3ad589a866f25ba437b7f2f6d5ced2',
	'3.4.8 506206e02f90c1f37e048eacaf9e8a3a7dc682fd27783eb0ff15a7d2dcc9c2af',
	'3.4.6 b2379b91bb4fac0a64867ce0621f9548dcab52232b86d7fcf0d311006f46a594',
	'3.4.4 6bd4fbb665f77899a488b381c5b6e9681fc57c60b669738f985fea714f3456c5',
	'3.4.2 4954d436c95c42aa258d4eb3fb95f8ecc5d7a3dc411f0f41ac2692d34b9b9e9c',
	'3.4.0 9ac2debb493e0d3e13dbd2729fb91f4bfeb00a0f4dff5e04b73cc9bac276b38d',
	'3.2.30 bb56270841f378478eefe20072c8a6ad54fe9508d904fb2550ea4bd206ece0f3',
	'3.2.28 24a30069af514a6c6b773bdc8ccca8b321661b251381acc1daeebf8c8f4a109a',
	'3.2.26 739356eef1192fff9d641c320a8f5ef4a10506b8927def4b9ceb764c7e947369',
	'3.2.24 ca7fe2ca54a97e047f5eff236e62ae87546e862f509f0a62fc6e564ded3c6a95',
	'3.2.22 3d60068b1e5c83c66bb14c325dfef46f8fcc380735b4591de6f5e7b9738929d1',
	'3.2.20 d76454913ea6f5f38856fbf00578d8e39daf842887f3396c95608414680250f7',
	'3.2.18 208028b3b6225b3c9eae3942e50ed243d8798b4b3a56b98a59b3f7e37baa55fd',
	'3.2.16 0cc7430fb827c1f843e31b8b26ba7f083b1eeb8f6315a65d3744fd4d25b6c373',
]
activity_class :: 'io.w.android.sdl.WSDLActivity' // the activity in `java/`

// plugin returns the SDL build plugin
pub fn plugin() build_android.Plugin {
	return build_android.Plugin{
		name:     'sdl'
		version:  default_sdl_version
		describe: describe
		doctor:   doctor_section
		resolve:  resolve
		native:   native
		package:  package
	}
}

// SDLSource is an unpacked SDL source release.
struct SDLSource {
	root    string // root of the SDL source distribution
	version string
}

fn describe(req &build_android.Request) !build_android.Describe {
	return build_android.Describe{
		lib_name:      'main' // TODO: currently hardcoded everywhere...
		package_id:    'io.w.android.sdl'
		activity_name: activity_class
		// SDL's Android Java skeleton uses mipmaps
		icon_mipmaps:  true
		log_tags:      ['SDL', 'SDL/APP']
	}
}

fn resolve(req &build_android.Request) !build_android.Resolve {
	return build_android.Resolve{
		// SDL's Android Java uses lambdas. With source level 7 the build failed with "lambda expressions are not
		// supported in -source 7" and vab-sdl replaced `SDLAudioManager.java`, which made audio *device* selection
		// unavailable.
		java_min_8: true
		min_sdk:    21 // `minSdkVersion` of SDL's `android-project`
	}
}

fn doctor_section(req &build_android.Request) !doctor.Section {
	a := context.@allocator
	section := doctor.Section{
		title: 'SDL'
		items: []doctor.Item{@allocator: a}
	}
	version := req.arg('version', default_sdl_version)
	section.items << doctor.Item{
		key:    'Version'
		value:  version
		source: if version == default_sdl_version { 'default' } else { '-plugin-arg sdl:version' }
	}
	home := os.getenv('SDL_HOME', a) or { '' }
	if home != '' {
		src := sdl_source_of(home, a) or {
			section.items << doctor.Item{
				key:    'Source'
				value:  home
				status: .error
				source: 'env SDL_HOME'
				remedy: err.msg()
			}
			return section
		}
		section.items << doctor.Item{
			key:    'Source'
			value:  '${src.root} (${src.version})'@(a)
			source: 'env SDL_HOME'
		}
	} else {
		sha := release_sha256(version)
		section.items << doctor.Item{
			key:    'Source'
			value:  os.join_path(req.cache_dir, 'src', 'SDL3', version, a)
			status: if sha == '' { .error } else { .ok }
			source: if sha == '' { 'unknown version' } else { sdl_url(version, a) }
			remedy: if sha == '' { 'use one of ${supported_versions(a)}'@(a) } else { '' }
		}
	}
	section.items << doctor.Item{
		key:   'Cache'
		value: req.cache_dir
	}
	return section
}

fn native(req &build_android.NativeRequest) !build.Native {
	a := context.@allocator
	src := sdl_source(&req.req, a)!
	sdl := sdl_library(req, &src, a)!
	built := build_android.build_library(req, &sdl, req.req.cache_dir, a)!
	entry_lib := build_android.Library{
		name:    'sdl_main'
		kind:    .static
		sources: [build_android.Source{path: os.join_path_single(req.req.plugin_dir, 'sdl_main.c', a)}]
	}
	entry := build_android.build_library(req, &entry_lib, req.req.cache_dir, a)!
	n := build.Native{
		cflags:  ['-I${os.join_path_single(src.root, 'include', a)}'@(a)]
		ldflags: []string{@allocator: a}
		objects: [entry.path]
		// `JNI_OnLoad` registers the JNI methods of SDL's Java
		entries: ['SDL_main', 'JNI_OnLoad']
	}

	// `-lSDL3` of the `sdl` module finds the static `libSDL3.a` in this dir
	n.ldflags << '-L${os.dir(built.path, a)}'@(a)
	n.ldflags << built.path
	for l in built.libs {
		n.ldflags << l
	}
	for f in built.ld_flags {
		n.ldflags << f
	}
	// hidapi is C++, `libmain.so` is the only native lib of the app so the C++ runtime is linked statically
	n.ldflags << '-lc++_static'
	n.ldflags << '-lc++abi'
	return n
}

fn package(req &build_android.Request) !build_android.Package {
	a := context.@allocator
	src := sdl_source(req, a)!
	return build_android.Package{
		java_dirs:      [
			os.join_path(src.root, 'android-project', 'app', 'src', 'main', 'java', a),
			os.join_path_single(req.plugin_dir, 'java', a),
		]
		permissions:    [
			// Allow access to the vibrator
			'android.permission.VIBRATE',
		]
		features:       [
			// Touchscreen support
			'android.hardware.touchscreen',
			// Game controller support
			'android.hardware.bluetooth',
			'android.hardware.gamepad',
			'android.hardware.usb.host',
			// External mouse input events
			'android.hardware.type.pc',
		]
		activity_class: activity_class
		activity_attrs: [
			build.KeyValue{key: 'android:alwaysRetainTaskState', value: 'true'},
			build.KeyValue{key: 'android:launchMode', value: 'singleInstance'},
			build.KeyValue{key: 'android:configChanges', value: 'layoutDirection|locale|orientation|uiMode|screenLayout|screenSize|smallestScreenSize|keyboard|keyboardHidden|navigation'},
		]
		activity_xml:   [
			// Let Android know that we can handle some USB devices and should receive this event
			'<intent-filter><action android:name="android.hardware.usb.action.USB_DEVICE_ATTACHED"/></intent-filter>',
		]
		gles_version:   3
	}
}

// sdl_source returns the SDL source of `req`: `SDL_HOME` if set, otherwise the release of the `version` plugin
// argument, downloaded and unpacked into the cache.
fn sdl_source(req &build_android.Request, a mem.Allocator) !SDLSource {
	version := req.arg('version', default_sdl_version)
	sha := release_sha256(version)
	if sha == '' && (os.getenv('SDL_HOME', a) or { '' }) == '' {
		return error('SDL ${version} is not supported, use one of ${supported_versions(a)} or set `SDL_HOME`'@error)
	}
	root := build_android.fetch(
		name:         'SDL3'
		version:      version
		url:          sdl_url(version, a)
		sha256:       sha
		env_override: 'SDL_HOME'
		cache_dir:    os.join_path_single(req.cache_dir, 'src', a)
		verbosity:    req.verbosity
		allocator:    a
	)!
	src := sdl_source_of(root, a)!
	if src.version != version && req.verbosity > 0 {
		message.println(.notice, 'Building SDL ${src.version} of "${src.root}" (`SDL_HOME`), not ${version}'@(a))
	}
	return src
}

// sdl_source_of returns the SDL source in `path` and its version from `include/SDL3/SDL_version.h`.
fn sdl_source_of(path string, a mem.Allocator) !SDLSource {
	root := path.trim_right('/\\', a)
	if !os.is_dir(root, a) {
		return error('"${path}" is not a directory'@error)
	}
	sdl_version_h := os.join_path(root, 'include', 'SDL3', 'SDL_version.h', a)
	lines := os.read_lines(sdl_version_h, a) or {
		return error('could not read "${sdl_version_h}" to identify the version of SDL3 in "${path}": ${err.msg()}'@error)
	}
	major := 0
	minor := 0
	micro := 0
	for line in lines {
		if !line.starts_with('#define') {
			continue
		}
		if line.contains('SDL_MAJOR_VERSION') {
			major = line.all_after('SDL_MAJOR_VERSION', a).trim_space(a).int()
		} else if line.contains('SDL_MINOR_VERSION') {
			minor = line.all_after('SDL_MINOR_VERSION', a).trim_space(a).int()
		} else if line.contains('SDL_MICRO_VERSION') {
			micro = line.all_after('SDL_MICRO_VERSION', a).trim_space(a).int()
		}
	}
	if major != 3 {
		return error('"${path}" is not an SDL3 source release (version ${major}.${minor}.${micro} in "${sdl_version_h}")'@error)
	}
	return SDLSource{
		root:    root
		version: '${major}.${minor}.${micro}'@(a)
	}
}

fn sdl_url(version string, a mem.Allocator) string {
	return 'https://github.com/libsdl-org/SDL/releases/download/release-${version}/SDL3-${version}.zip'@(a)
}

// release_sha256 returns the SHA-256 of the source release `version`, or an empty string if it is not known.
fn release_sha256(version string) string {
	for r in sdl_releases {
		if r.starts_with('${version} '@temp) {
			return r.all_after(' ', context.@allocator)
		}
	}
	return ''
}

fn supported_versions(a mem.Allocator) string {
	versions := []string{@allocator: a}
	for r in sdl_releases {
		versions << r.all_before(' ', a)
	}
	return versions.join(', ', a)
}

// sdl_library returns SDL3 as a static library, with the sources and flags of SDL's `Android.mk` for `src.version`.
fn sdl_library(req &build_android.NativeRequest, src &SDLSource, a mem.Allocator) !build_android.Library {
	version := semver.parse(src.version, a) or { return error('invalid SDL version "${src.version}"'@error) }
	is_3_4 := version >= semver.version(3, 4, 0)
	s := os.join_path_single(src.root, 'src', a)
	// TODO: check these from time to time https://wiki.libsdl.org/SDL3/Android
	// NOTE: for guidance there's a list of files in the `Android.mk` file located at the root of the SDL3 project.
	dirs := []string{@allocator: a}
	dirs << ''
	for d in [
		// 'atomic', // See below
		'audio',
		'audio/aaudio',
		'audio/android',
		'audio/dummy',
		'audio/openslES',
		'camera',
		'camera/android',
		'camera/dummy',
		'core',
		'core/android',
		'cpuinfo',
		'dialog',
		'dialog/android',
		'dynapi',
		'events',
		'filesystem',
		'filesystem/android',
		'filesystem/posix',
		'gpu',
		'gpu/vulkan',
		'haptic',
		'haptic/dummy',
	] {
		dirs << d
	}
	if is_3_4 {
		dirs << 'haptic/hidapi'
	}
	for d in [
		'haptic/android',
		'hidapi',
		'hidapi/android',
		'io',
		'io/io_uring',
		'io/generic',
		'joystick',
		'joystick/android',
		'joystick/dummy',
		'joystick/steam',
		'joystick/virtual',
		'joystick/hidapi',
		'libm',
		'loadso/dlopen',
		'locale',
		'locale/android',
		'main',
		'main/generic',
		'misc',
		'misc/android',
		'power',
		'power/android',
		'process',
		'process/dummy',
		// Render
		'render',
		'render/gpu',
		'render/vulkan',
		'render/opengl',
		'render/opengles2',
		'render/software',
		//
		'sensor',
		'sensor/android',
		'sensor/dummy',
		'stdlib',
		'storage',
		'storage/generic',
		'thread',
		// NOTE: not `thread/generic` (vab-sdl had it??), the mutex is made of semaphores and its semaphore of
		// mutexes, `SDL_CreateMutex` and `SDL_CreateSemaphore` then call each other until the stack overflows.
		// SDL's `Android.mk` only has `thread/pthread` ...
		'thread/pthread',
		'time',
		'time/unix',
		'timer',
		'timer/unix',
		'tray',
	] {
		dirs << d
	}
	if !is_3_4 {
		dirs << 'tray/unix'
	}
	for d in [
		'tray/dummy',
		'video',
		'video/android',
		'video/dummy',
		'video/khronos/vulkan',
		'video/khronos/vk_video',
		'video/khronos/KHR',
		'video/khronos/GLES3',
		'video/khronos/GLES2',
		'video/khronos/EGL',
		'video/yuv2rgb',
		'video/offscreen',
	] {
		dirs << d
	}
	sources := []build_android.Source{@allocator: a}
	for d in dirs {
		for f in files_with_ext(os.join_path_single(s, d, a), '.c', a) {
			sources << build_android.Source{
				path: f
			}
		}
	}
	// C files that should compile as arm (not thumb)
	for f in ['SDL_atomic.c', 'SDL_spinlock.c'] {
		sources << build_android.Source{
			path:     os.join_path(s, 'atomic', f, a)
			arm_mode: .arm
		}
	}
	for f in files_with_ext(os.join_path(s, 'hidapi', 'android', a), '.cpp', a) {
		sources << build_android.Source{
			path: f
			lang: .cpp
		}
	}
	flags := []string{@allocator: a}
	for f in [
		'-Wall',
		'-Wextra',
		'-Wdocumentation',
		'-Wdocumentation-unknown-command',
		'-Wmissing-prototypes',
		'-Wunreachable-code-break',
		'-Wunneeded-internal-declaration',
		'-Wmissing-variable-declarations',
		'-Wfloat-conversion',
		'-Wshorten-64-to-32',
		'-Wunreachable-code-return',
		'-Wshift-sign-overflow',
		'-Wstrict-prototypes',
		'-Wkeyword-macro',
		// SDL/JNI specifics that aren't fixed yet
		'-Wno-unused-parameter',
		'-Wno-sign-compare',
	] {
		flags << f
	}
	defines := []string{@allocator: a}
	defines << 'GL_GLEXT_PROTOTYPES'
	if is_3_4 {
		defines << 'SDL_HAPTIC_ANDROID'
	}
	include := os.join_path_single(src.root, 'include', a)
	cpu_features_root := os.join_path(req.req.ndk_root, 'sources', 'android', 'cpufeatures', a)
	return build_android.Library{
		name:     'SDL3'
		kind:     .static
		sources:  sources
		includes: [
			include,
			s,
			os.join_path_single(include, 'build_config', a),
			cpu_features_root,
		]
		defines:  defines
		flags:    flags
		// TODO sokol mess it is GLESv3 now, old: '-ldl -lGLESv1_CM -lGLESv2 -lOpenSLES -llog -landroid'
		ld_flags: ['-ldl', '-lGLESv1_CM', '-lGLESv3', '-lOpenSLES', '-llog', '-landroid']
		exports:  build_android.Exports{
			includes: [include]
		}
		deps:     [
			build_android.Library{name: 'cpufeatures', kind: .static, sources: [build_android.Source{path: os.join_path_single(cpu_features_root, 'cpu-features.c', a)}], includes: [cpu_features_root], flags: ['-Wall', '-Wextra', '-Werror']},
		]
	}
}

// files_with_ext returns the files ending with `ext` in `dir`, sorted, or none if `dir` does not exist.
fn files_with_ext(dir string, ext string, a mem.Allocator) []string {
	files := []string{@allocator: a}
	entries := os.ls(dir, a) or { return files }
	entries.sort()
	for entry in entries {
		if entry.ends_with(ext) {
			files << os.join_path_single(dir, entry, a)
		}
	}
	return files
}
