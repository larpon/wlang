// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import semver
$import w.build

// JDK is the Java JDK found on the host. `root` is empty if no JDK is found.
pub struct JDK {
	root      string
	source    string // how `root` was found: env variable or `PATH`
	allocator mem.Allocator
}

// find returns the Java JDK of the host: `JAVA_HOME`, else two levels above the real path of `javac` in `PATH`.
pub fn find(a mem.Allocator) JDK {
	alloc :: __pick_allocator(a, context.@allocator)
	java_home := build.env_path('JAVA_HOME', alloc)
	if java_home != '' {
		return JDK{
			allocator: alloc
			root:      java_home.trim_right('/\\', alloc)
			source:    'env JAVA_HOME'
		}
	}
	possible_symlink := os.find_abs_path_of_executable('javac${build.dot_exe}', alloc) or {
		return JDK{
			allocator: alloc
		}
	}
	root := os.real_path(os.join_path(os.dir(os.real_path(possible_symlink, alloc), alloc), '..', alloc), alloc)
	return JDK{
		allocator: alloc
		root:      root.trim_right('/\\', alloc)
		source:    'found via `javac` in PATH'
	}
}

// is_found returns `true` if the JDK can be located on the host machine.
pub fn (j &JDK) is_found() bool {
	return j.root != '' && os.exists(j.root, j.allocator)
}

// tool returns the path of the JDK tool `name` (`javac`, `java`, `keytool`, `jarsigner`), or an error.
pub fn (j &JDK) tool(name string) !string {
	a := j.allocator
	if j.root != '' {
		path := os.join_path(j.root, 'bin', '${name}${build.dot_exe}'@(a), a)
		if os.is_file(path, a) {
			return path
		}
	}
	in_path := os.find_abs_path_of_executable('${name}${build.dot_exe}'@(a), a) or {
		return error('no `${name}${build.dot_exe}` could be located in "${os.join_path_single(j.root, 'bin', a)}"'@error)
	}
	return in_path
}

// java_exe returns the `java` executable, the one in the JDK if found, else the one in `PATH`.
pub fn (j &JDK) java_exe() string {
	return j.tool('java') or { 'java${build.dot_exe}'@(j.allocator) }
}

// version returns the version of the JDK (from `javac`), or an empty string.
// NOTE: Java 9 returns just "9" W returns the version as "9.0.0"
pub fn (j &JDK) version() string {
	a := j.allocator
	javac := j.tool('javac') or { return '' }
	// Fast - but not most reliable way
	res := build.run([javac, '-version'], allocator: a)
	version := ''
	if res.exit_code == 0 {
		version = version_in_text(res.output, a)
	}
	// Slow - but more reliable way, using Java itself
	if version == '' {
		version = j.java_version_by_running_java()
	}
	v := semver.coerce(version, a) or { return version }
	return v.str(a)
}

// java_version_by_running_java returns `System.getProperty("java.version")` of a compiled and run Java class.
fn (j &JDK) java_version_by_running_java() string {
	a := j.allocator
	javac := j.tool('javac') or { return '' }
	dir := os.join_path(build.cache_dir(a), 'android', 'java_version', a)
	os.mkdir_all(dir, allocator: a) or { return '' }
	src := os.join_path_single(dir, 'JavaVersion.java', a)
	java_source := 'public class JavaVersion { public static void main(String[] args) { System.out.format("%s", System.getProperty("java.version")); } }'
	os.write_file(src, java_source, a) or { return '' }
	if build.run([javac, src], allocator: a).exit_code != 0 {
		return ''
	}
	r := build.run([j.java_exe(), '-cp', dir, 'JavaVersion'], allocator: a)
	if r.exit_code != 0 {
		return ''
	}
	return r.output.trim_space(a)
}

// version_in_text returns the first `x`, `x.y` or `x.y.z` version in `text`, or an empty string.
fn version_in_text(text string, a mem.Allocator) string {
	start := -1
	for i, c in text {
		if c.is_digit() {
			if start < 0 {
				start = i
			}
			continue
		}
		if c == `.` && start >= 0 && i + 1 < int(text.len) && text[i + 1].is_digit() {
			continue
		}
		if start >= 0 {
			return text.substr(start, i, a)
		}
	}
	if start >= 0 {
		return text.substr(start, int(text.len), a)
	}
	return ''
}

// jre_vendor_notice returns a notice if the `java` runtime is not OpenJDK or Oracle's, an empty string otherwise.
// Some Java distributions like IBM's Semeru may be incompatible with some of the Android SDK tools needed.
pub fn (j &JDK) jre_vendor_notice() string {
	a := j.allocator
	res := build.run([j.java_exe(), '-version'], allocator: a)
	if res.exit_code != 0 {
		return ''
	}
	if res.output.contains('OpenJDK') || res.output.contains('Java(TM)') {
		return ''
	}
	return 'We recommend using OpenJDK\'s Temurin release from https://adoptium.net\nInstalled Java shows:\n${res.output}'@(a)
}

// java_env returns the environment changes for the SDK tools that are scripts running `java` (`d8`, `apksigner`,
// `sdkmanager`, ...): `JAVA_HOME` is the found JDK and its `bin` is first in `PATH`, so they use the same Java.
pub fn (j &JDK) java_env() #[string]string {
	a := j.allocator
	env := #[string]string{@allocator: a}
	if j.root == '' {
		return env
	}
	sep := $if @os.windows { ';' } $else { ':' }
	path := os.getenv('PATH', a) or { '' }
	env['JAVA_HOME'] = j.root
	env['PATH'] = '${os.join_path_single(j.root, 'bin', a)}${sep}${path}'@(a)
	return env
}
