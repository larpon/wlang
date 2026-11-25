// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import term.message

// copy_assets copies the assets of an app into the dir `assets_path`.
// * `assets` dir next to the input
// * `assets` dir of the current dir
// * `opt.assets`
// * `extra`
// NOTE: W examples also bundles `assets` dir of `examples`
pub fn copy_assets(opt &Options, extra []string, assets_path string) ! {
	a := opt.allocator
	os.mkdir_all(assets_path, allocator: a)!
	included := []string{@allocator: a}
	assets_by_side_path := if os.is_file(opt.input, a) { os.dir(opt.input, a) } else { opt.input }
	// Look for "assets" dir in same location as input
	assets_by_side := os.join_path_single(assets_by_side_path, 'assets', a)
	if os.is_dir(assets_by_side, a) {
		opt.verbose(1, 'Including assets from "${assets_by_side}"'@(a))
		os.cp_all(assets_by_side, assets_path, false, a)!
		included << os.real_path(assets_by_side, a)
	}

	// Look for "assets" in dir above input dir.
	// This is mostly an exception for the shared example assets in W examples.
	// if os.real_path(assets_by_side_path, a).contains(os.join_path('w', 'examples', a)) {
	// 	assets_above := os.real_path(os.join_path(assets_by_side_path, '..', 'assets', a), a)
	// 	if os.is_dir(assets_above, a) {
	// 		if assets_above in included {
	// 			opt.verbose(2, 'Skipping "${assets_above}" since it\'s already included'@(a))
	// 		} else {
	// 			opt.verbose(1, 'Including assets from "${assets_above}"'@(a))
	// 			os.cp_all(assets_above, assets_path, false, a)!
	// 			included << assets_above
	// 		}
	// 	}
	// }

	// Look for "assets" dir in current dir
	if os.is_dir('assets', a) {
		resolved := os.real_path(os.join_path_single(os.getwd(a), 'assets', a), a)
		if resolved in included {
			opt.verbose(2, 'Skipping "assets" since it\'s already included')
		} else {
			message.println(.notice, 'Including assets from "assets" in the current directory'@(a))
			os.cp_all('assets', assets_path, false, a)!
			included << resolved
		}
	}

	// Look in user provided dirs
	user_assets := []string{@allocator: a}
	for p in opt.assets {
		user_assets << p
	}
	for p in extra {
		user_assets << p
	}
	for user_asset in user_assets {
		if os.is_dir(user_asset, a) {
			resolved := os.real_path(user_asset, a)
			if resolved in included {
				opt.verbose(2, 'Skipping "${user_asset}" since it\'s already included'@(a))
			} else {
				opt.verbose(1, 'Including assets from "${user_asset}"'@(a))
				os.cp_all(user_asset, assets_path, false, a)!
				included << resolved
			}
		} else {
			os.cp(user_asset, os.join_path_single(assets_path, os.file_name(user_asset, a), a), allocator: a) or {
				message.println(.notice, 'Skipping invalid or non-existent asset file "${user_asset}"'@(a))
			}
		}
	}
}
