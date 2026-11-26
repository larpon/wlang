// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import encoding.xml
$import image
$import image.png
$import term.message
$import w.build

pub default_activity_class :: 'io.w.android.WActivity' // the activity shipped in `platforms/android`

pub struct PackageExtras {
	java_dirs      []string // Java source dirs
	res_dirs       []string // resource dirs, copied on top of `res/`
	assets         []string // asset dirs or files
	permissions    []string // `uses-permission` names
	features       []string // `uses-feature` names, `<name>:required` for required ones
	activity_class string // replaces the activity class of the manifest
	manifest_attrs #[string]string // extra `application` attributes
	activity_attrs #[string]string // extra `activity` attributes, e.g. `android:launchMode`
	activity_xml   []string // extra XML inside `activity` (intent filters, meta-data)
	gles_version   int // `uses-feature android:glEsVersion`, 0 for none
	patches        []Patch // replacements in files of the prepared package base
	vulkan         bool // `uses-feature android.hardware.vulkan.level`
}

// PackageBase is the prepared "package base files" / app skeleton and useful paths within it.
pub struct PackageBase {
	package_path string // path to the base setup
	assets_path  string // path to assets
	java_dirs    []string // Java source dirs to compile
	res_path     string
	manifest     string // path of the `AndroidManifest.xml`
}

// default_base_files_path returns the package base files shipped with W, `<w_root>/platforms/android`.
pub fn default_base_files_path(w_root string, a mem.Allocator) string {
	$if @d.app_default_base_files_path {
		return @d.app_default_base_files_path
	}
	return os.join_path(w_root, 'platforms', 'android', a)
}

// activity_class returns the fully qualified class name of the main activity of `opt`.
pub fn activity_class(opt &Options, extras &PackageExtras) string {
	a := opt.allocator
	if extras.activity_class != '' {
		return extras.activity_class
	}
	if opt.activity_name == opt.default_activity_name || opt.activity_name == '' {
		return default_activity_class
	}
	if opt.activity_name.contains('.') {
		return opt.activity_name
	}
	return '${opt.common.app_id}.${opt.activity_name}'@(a)
}

// prepare_package_base prepares, modifies a "package base files" / app skeleton
// and returns useful paths to itself and paths within it.
//
// An "Package base files" / App skeleton" is a special structure of files and
// directories that the packaging step use as a basis to make the final APK or AAB package.
// prepare_package_base is run before the Java tooling does the actual packaging.
//
// Preparing includes operations such as:
// * Creating the directory structures that are returned
// * Generating `AndroidManifest.xml` and `res/values/w_strings.xml`
// * Moving files into place
// * Copy assets to a location where the packaging can pick them up
pub fn prepare_package_base(opt &Options, base_files string, extras &PackageExtras) !PackageBase {
	a := opt.allocator
	opt.verbose(1, 'Preparing ${opt.package_format} base')
	package_path := os.join_path(opt.common.work_dir, 'package', opt.package_format, a)
	opt.verbose(2, 'Removing previous package directory "${package_path}"'@(a))
	os.rmdir_all(package_path, a) or {}
	os.mkdir_all(package_path, allocator: a)!
	if os.is_dir(base_files, a) {
		opt.verbose(2, 'Copying base files from "${base_files}" to "${package_path}"'@(a))
		print_files(opt, base_files)
		os.cp_all(base_files, package_path, true, a)!
	} else {
		return error('the package base files "${base_files}" are missing'@error)
	}
	// Overrides: `platforms/android` of the project, then `-platform-dir`.
	// NOTE: vab also treated a `java/` dir next to the input as overrides. It is not used any more, the heuristic
	// risked accidental copying of huge data amounts. `jni` dirs are not special either.
	overrides := []string{@allocator: a}
	input_dir := if os.is_dir(opt.common.input, a) { opt.common.input } else { os.dir(opt.common.input, a) }
	project_platform := os.join_path(input_dir, 'platforms', 'android', a)
	if os.is_dir(project_platform, a) {
		overrides << project_platform
	}
	if opt.platform_dir != '' {
		if !os.is_dir(opt.platform_dir, a) {
			return error('the platform dir "${opt.platform_dir}" (-platform-dir) is not a directory'@error)
		}
		overrides << opt.platform_dir
	}
	for dir in overrides {
		opt.verbose(2, 'Copying base file overrides from "${dir}" to "${package_path}"'@(a))
		print_files(opt, dir)
		os.cp_all(dir, package_path, true, a)!
	}
	for pt in extras.patches {
		apply_patch(package_path, pt, a)!
	}
	for dir in extras.res_dirs {
		os.cp_all(dir, os.join_path_single(package_path, 'res', a), true, a)!
	}
	opt.verbose(1, 'Modifying base files...')
	manifest := os.join_path_single(package_path, 'AndroidManifest.xml', a)
	if os.is_file(manifest, a) {
		// user manifest replace the generated
		check_user_manifest(opt, manifest, extras)
	} else {
		os.write_file(manifest, manifest_xml(opt, extras)!, a)!
	}
	values := os.join_path(package_path, 'res', 'values', a)
	os.mkdir_all(values, allocator: a)!
	os.write_file(os.join_path_single(values, 'w_strings.xml', a), strings_xml(opt)!, a)!
	java_dirs := []string{@allocator: a}
	java_dir := os.join_path_single(package_path, 'java', a)
	if os.is_dir(java_dir, a) {
		java_dirs << java_dir
	}
	for dir in extras.java_dirs {
		java_dirs << dir
	}
	return PackageBase{
		package_path: package_path
		assets_path:  prepare_assets(opt, package_path, extras)!
		java_dirs:    java_dirs
		res_path:     os.join_path_single(package_path, 'res', a)
		manifest:     manifest
	}
}

fn print_files(opt &Options, dir string) {
	if opt.common.verbosity > 2 {
		for f in os.walk_ext(dir, '', hidden: true, allocator: opt.allocator) {
			println(f)
		}
	}
}

// manifest_xml returns the `AndroidManifest.xml` of `opt` and `extras`.
pub fn manifest_xml(opt &Options, extras &PackageExtras) !string {
	a := opt.allocator
	x := xml.make_writer(allocator: a)
	x.declaration()!
	x.start_element('manifest')!
	x.attribute('xmlns:android', 'http://schemas.android.com/apk/res/android')!
	x.attribute('package', opt.common.app_id)!
	x.attribute('android:versionCode', opt.version_code.str())!
	x.attribute('android:versionName', if opt.common.version != '' { opt.common.version } else { '1.0' })!
	x.attribute('android:installLocation', 'auto')!
	// When building with Android native it's recommended (even, sometimes, quite necessary) that the API level
	// native code is compiled for is the minSdkVersion. W compiles native code for `min_sdk`.
	x.start_element('uses-sdk')!
	x.attribute('android:minSdkVersion', opt.min_sdk.str())!
	x.attribute('android:targetSdkVersion', opt.api_level.str())!
	x.end_element()!
	if extras.gles_version > 0 {
		x.start_element('uses-feature')!
		x.attribute('android:glEsVersion', '0x000${extras.gles_version}0000'@(a))!
		x.attribute('android:required', 'true')!
		x.end_element()!
	}
	if extras.vulkan {
		x.start_element('uses-feature')!
		x.attribute('android:name', 'android.hardware.vulkan.level')!
		x.attribute('android:required', 'true')!
		x.end_element()!
	}
	features := []string{@allocator: a}
	for f in opt.features {
		features << f
	}
	for f in extras.features {
		if f !in features {
			features << f
		}
	}
	for f in features {
		x.start_element('uses-feature')!
		x.attribute('android:name', f.all_before(':', a))!
		x.attribute('android:required', if f.ends_with(':required') { 'true' } else { 'false' })!
		x.end_element()!
	}
	permissions := []string{@allocator: a}
	for p in opt.permissions {
		permissions << p
	}
	for p in extras.permissions {
		if p !in permissions {
			permissions << p
		}
	}
	for p in permissions {
		x.start_element('uses-permission')!
		x.attribute('android:name', p)!
		x.end_element()!
	}
	x.start_element('application')!
	x.attribute('android:label', '@string/w_app_name')!
	x.attribute('android:icon', '@mipmap/icon')!
	x.attribute('android:hasCode', 'true')!
	x.attribute('android:theme', '@android:style/Theme.NoTitleBar.Fullscreen')!
	// the `.so` files are stored uncompressed and page aligned. Android load them from the package
	x.attribute('android:extractNativeLibs', 'false')!
	if !opt.common.is_prod {
		x.attribute('android:debuggable', 'true')!
	}
	for k, v in extras.manifest_attrs {
		x.attribute(k, v)!
	}
	x.start_element('activity')!
	x.attribute('android:name', activity_class(opt, extras))!
	if 'android:configChanges' !in extras.activity_attrs {
		// the native window gets resized instead of the activity being recreated, which would restart the program
		x.attribute('android:configChanges', 'layoutDirection|locale|orientation|uiMode|screenLayout|screenSize|smallestScreenSize|keyboard|keyboardHidden|navigation')!
	}
	if 'android:launchMode' !in extras.activity_attrs {
		x.attribute('android:launchMode', 'singleTask')!
	}
	// required from API level 31 for activities with an intent filter
	x.attribute('android:exported', 'true')!
	for k, v in extras.activity_attrs {
		x.attribute(k, v)!
	}
	x.start_element('meta-data')!
	x.attribute('android:name', 'android.app.lib_name')!
	x.attribute('android:value', opt.lib_name)!
	x.end_element()!
	x.start_element('intent-filter')!
	x.start_element('action')!
	x.attribute('android:name', 'android.intent.action.MAIN')!
	x.end_element()!
	x.start_element('category')!
	x.attribute('android:name', 'android.intent.category.LAUNCHER')!
	x.end_element()!
	x.end_element()! // intent-filter
	for fragment in extras.activity_xml {
		// fragments use namespace prefixes of the manifest, like `android:`
		doc := xml.parse(fragment, namespaces: false, allocator: a) or {
			message.eprintln(.warning, 'ignoring invalid XML of a plugin: ${err.msg()}'@(a))
			continue
		}
		x.write_node(doc.root)!
		doc.free()
	}
	x.end_element()! // activity
	x.end_element()! // application
	x.end_element()! // manifest
	return x.to_string(a)!
}

// check_user_manifest warns about each value of a user `AndroidManifest.xml` that differs from the options,
// a launch with `am start -n package/activity` depends on these "VIP fields".
fn check_user_manifest(opt &Options, path string, extras &PackageExtras) {
	a := opt.allocator
	doc := xml.parse_file(path, allocator: a) or {
		message.eprintln(.warning, 'could not read "${path}": ${err.msg()}'@(a))
		return
	}
	defer {
		doc.free()
	}
	message.println(.notice, 'Using the manifest "${path}" as it is'@(a))
	root := doc.root
	if v := root.attribute_value('package') {
		if v != opt.common.app_id {
			message.eprintln(.warning, 'package "${v}" of "${path}" is not the package id "${opt.common.app_id}"'@(a))
		}
	}
	if sdk := root.find_child('uses-sdk') {
		if v := sdk.attribute_value('android:minSdkVersion') {
			if v != opt.min_sdk.str() {
				message.eprintln(.warning, 'android:minSdkVersion "${v}" of "${path}" is not the minimum SDK version ${opt.min_sdk} native code is compiled for'@(a))
			}
		}
	}
	if application := root.find_child('application') {
		if activity := application.find_child('activity') {
			if v := activity.attribute_value('android:name') {
				want := activity_class(opt, extras)
				if v != want && '${opt.common.app_id}${v}'@(a) != want {
					message.eprintln(.warning, 'activity "${v}" of "${path}" is not the activity "${want}" W starts'@(a))
				}
			}
		}
	}
}

// strings_xml returns `res/values/w_strings.xml`.
fn strings_xml(opt &Options) !string {
	a := opt.allocator
	x := xml.make_writer(allocator: a)
	x.declaration()!
	x.start_element('resources')!
	for pair in [['w_app_name', opt.common.app_name], ['w_lib_name', opt.lib_name], ['w_package_name', opt.common.app_id]] {
		x.start_element('string')!
		x.attribute('name', pair[0])!
		x.text(pair[1])!
		x.end_element()!
	}
	x.end_element()!
	return x.to_string(a)!
}

// prepare_assets copies the icon and the assets into the package base and returns the assets path.
fn prepare_assets(opt &Options, package_path string, extras &PackageExtras) !string {
	a := opt.allocator
	opt.verbose(1, 'Copying assets...')
	icon_path := os.join_path(package_path, 'res', 'mipmap', a)
	if opt.common.icon != '' {
		if os.is_file(opt.common.icon, a) && opt.common.icon.to_lower(a).ends_with('.png') {
			os.mkdir_all(icon_path, allocator: a)!
			icon_file := os.join_path_single(icon_path, 'icon.png', a)
			opt.verbose(1, 'Copying icon...')
			os.rm(icon_file, a) or {}
			os.cp(opt.common.icon, icon_file, allocator: a)!
		} else {
			message.println(.notice, 'Skipping icon "${opt.common.icon}", it is not a .png file'@(a))
		}
	}
	if opt.icon_mipmaps {
		template_icon_file := os.join_path_single(icon_path, 'icon.png', a)
		if os.is_file(template_icon_file, a) {
			opt.verbose(1, 'Generating mipmap icons...')
			make_icon_mipmaps(template_icon_file, os.join_path_single(package_path, 'res', a), a)!
		}
	}
	assets_path := os.join_path_single(package_path, 'assets', a)
	build.copy_assets(&opt.common, extras.assets, assets_path)!
	return assets_path
}

// make_icon_mipmaps writes `mipmap-<density>/icon.png` files of the sizes in `mipmap_icon_sizes` to `res_path`.
fn make_icon_mipmaps(icon_file string, res_path string, a mem.Allocator) ! {
	img := png.read_file(icon_file, a)!
	defer {
		img.free()
	}
	for size in mipmap_icon_sizes {
		density := match size {
			192 { 'xxxhdpi' }
			144 { 'xxhdpi' }
			96 { 'xhdpi' }
			72 { 'hdpi' }
			else { 'mdpi' }
		}
		resized := image.copy_resized(&img, size, size, allocator: a)!
		defer {
			resized.free()
		}
		dir := os.join_path_single(res_path, 'mipmap-${density}'@(a), a)
		os.mkdir_all(dir, allocator: a)!
		png.write_file(os.join_path_single(dir, 'icon.png', a), &resized, allocator: a)!
	}
}

// apply_patch replaces `pt.old` with `pt.new` in `pt.file` of the package base, it fails if `pt.old` is not found
// exactly once. It replaces the string replacements and file overwrites the plugin tools of vab did.
fn apply_patch(package_path string, pt Patch, a mem.Allocator) ! {
	path := os.join_path_single(package_path, pt.file, a)
	text := os.read_file(path, a) or { return error('patch: could not read "${path}": ${err.msg()}'@error) }
	count := text.count(pt.old)
	if count != 1 {
		return error('patch: the text to replace is found ${count} times in "${path}", it must be found once'@error)
	}
	os.write_file(path, text.replace_once(pt.old, pt.new, a), a)!
}
