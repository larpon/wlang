// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import android

libandroid_config :: $system_library 'libandroid'
$c libandroid_config {
	#include <android/configuration.h>
	$flag .ld -landroid
}

fn AConfiguration_new() &void $foreign libandroid_config
fn AConfiguration_delete(config &void) $foreign libandroid_config
fn AConfiguration_fromAssetManager(config &void, asset_manager &void) $foreign libandroid_config
fn AConfiguration_getDensity(config &void) i32 $foreign libandroid_config
fn AConfiguration_getSdkVersion(config &void) i32 $foreign libandroid_config
fn AConfiguration_getLanguage(config &void, out_language &u8) $foreign libandroid_config
fn AConfiguration_getCountry(config &void, out_country &u8) $foreign libandroid_config

c_density_default :: 0 // ACONFIGURATION_DENSITY_DEFAULT
c_density_any :: 0xfffe // ACONFIGURATION_DENSITY_ANY
c_density_none :: 0xffff // ACONFIGURATION_DENSITY_NONE

// current returns device configuration of the activity.
pub fn current() Config {
	config := Config{}
	native_config :: AConfiguration_new()
	if native_config == nil {
		return config
	}
	AConfiguration_fromAssetManager(native_config, android.asset_manager())
	density :: int(AConfiguration_getDensity(native_config))
	if density != c_density_default && density != c_density_any && density != c_density_none {
		config.density = density
	}
	config.sdk_version = int(AConfiguration_getSdkVersion(native_config))
	AConfiguration_getLanguage(native_config, &config.language[0])
	AConfiguration_getCountry(native_config, &config.country[0])
	AConfiguration_delete(native_config)
	return config
}
