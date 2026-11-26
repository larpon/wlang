// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w.build.android.ndk

// The defaults can be changed when `wlang` is built, with `-d app_default_<name>=<value>`.
// `default_min_sdk` is 21, the lowest API level supported of ~recent/current NDKs.
pub default_app_name :: $if @d.app_default_app_name { @d.app_default_app_name } $else { 'W App' }
pub default_package_id :: $if @d.app_default_package_id { @d.app_default_package_id } $else { 'io.w.android' }
pub default_activity_name :: $if @d.app_default_activity_name {
	@d.app_default_activity_name
} $else {
	'WActivity'
}
pub default_package_format :: $if @d.app_default_package_format { @d.app_default_package_format } $else { 'apk' }
pub default_min_sdk :: $if @d.app_default_min_sdk { @d.app_default_min_sdk } $else { '21' }

pub target_name :: 'android' // `-os` name of the target, the plugin file of a module is `platforms/android/android.w`

pub supported_package_formats :: [2]string{'apk', 'aab'} // `-package` values
pub supported_archs :: [4]string{'arm64', 'arm32', 'i386', 'amd64'} // `-arch` names of `ndk.supported_archs`, same order
pub supported_lib_folders :: [5]string{'armeabi', 'arm64-v8a', 'armeabi-v7a', 'x86', 'x86_64'} // `lib/<abi>` dirs of a package
pub mipmap_icon_sizes :: [5]int{192, 144, 96, 72, 48} // xxxhdpi, xxhdpi, xhdpi, hdpi, mdpi

// arch_to_abi returns the Android ABI name of the W arch or ABI name `arch`, or `none`.
pub fn arch_to_abi(arch string) ?string {
	for i, abi in ndk.supported_archs {
		if arch == supported_archs[i] || arch == abi {
			return abi
		}
	}
	return none
}

// abi_to_arch returns the W arch name (`-arch`) of the Android ABI `abi`.
pub fn abi_to_arch(abi string) string {
	for i, name in ndk.supported_archs {
		if abi == name {
			return supported_archs[i]
		}
	}
	return ''
}

// `Options`, `flags_list`, `all_flags`, `make_options`
$load './options.w'

// `target`
$load './target.w'

// `check_essentials`, `resolve`, `validate_env`, `check_package_id`
$load './resolve.w'

// `Problem`, `known_problems`, `problems_in_output`
$load './remedy.w'

// `install_components`, `remove_components`, `is_manageable`, `sdkmanager_version`
$load './install.w'

// `doctor`, `DoctorInfo`
$load './doctor.w'

// `adb_device_list`, `device_list`, `ensure_device_id`, ...
$load './adb.w'

// `CompileExtras`, `arch_build`, `lay_out_libs`
$load './compile.w'

// `prepare_package_base`, `manifest_xml`, `PackageExtras`
$load './base.w'

// `Keystore`, `resolve_keystore`, `default_keystore`
$load './keystore.w'

// `package`, `PackageOptions`
$load './package.w'

// `Signer`, `load_signer`, `sign_apk_file`, `sign_jar_file`, `verify_file`
$load './sign.w'

// `deploy`, `DeployOptions`, `ensure_device_id`, `kill_adb`
$load './deploy.w'

// `screenshot`, `adb_screenshot`
$load './screenshot.w'

// `start_emulator`, `list_avds`, `Emulator`
$load './emulator.w'

// `Plugin`, `Request`, `NativeRequest`, `Package`, ...
$load './plugin.w'

// `Plugins`, `load_plugins`, ...
$load './plugins.w'

// `Library`, `build_library`, `fetch`, native builds of plugins
$load './native.w'

// `prepare_artifact`, `arch_builds`, `package_artifact`, `run_artifact`, `platform_command`
$load './command.w'
