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
	alloc :: __pick_allocator(a, context.@allocator)
	found_sdk := sdk.find(alloc)
	return Env{
		sdk:       found_sdk
		ndk:       ndk.find(found_sdk.root, alloc)
		jdk:       java.find(alloc)
		allocator: alloc
	}
}

// `Env.sdkmanager`, `Env.adb`, `Env.aapt2`, `Env.bundletool`, ...
$load './tools.w'
