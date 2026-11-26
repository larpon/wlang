// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.build.android.sdk
$import w.build.android.ndk
$import w.build.android.java

// Env is the Android development environment found on the host.
// The SDK, NDK, Java and tools.
pub struct Env {
	sdk       sdk.SDK
	ndk       ndk.NDK
	jdk       java.JDK
	allocator mem.Allocator
}

// detect returns the `Env` of the host.
pub fn detect(a mem.Allocator) Env {
	found_sdk := sdk.find(a)
	return Env{
		sdk:       found_sdk
		ndk:       ndk.find(found_sdk.root, a)
		jdk:       java.find(a)
		allocator: a
	}
}

// `Env.sdkmanager`, `Env.adb`, `Env.aapt2`, `Env.bundletool`, ...
$load './tools.w'
