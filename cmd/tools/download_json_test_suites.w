// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os

// Downloads (clones) the latest versions of the external JSON test suites used by the tests in
// `modules/encoding/json/tests` into `modules/encoding/json/tests/testdata`.
// Usage: `cmd/wlang run cmd/tools/download_json_test_suites.w`

struct Suite {
	dir string // directory in `testdata`
	url string // git repository
}

c_suites :: [2]Suite{
	Suite{dir: 'json_schema_test_suite', url: 'https://github.com/json-schema-org/JSON-Schema-Test-Suite.git'},
	Suite{dir: 'json_test_suite', url: 'https://github.com/nst/JSONTestSuite.git'},
} // external test suites

fn main() {
	testdata_dir := os.join_path(@w.modules, 'encoding', 'json', 'tests', 'testdata')
	failed := 0
	for suite in c_suites {
		target := os.join_path(testdata_dir, suite.dir)
		if os.exists(target) {
			println('Removing "${target}"...'@temp)
			os.rmdir_all(target) or {
				eprintln('could not remove "${target}": ${err.msg()}'@temp)
				failed++
				continue
			}
		}
		println('Cloning ${suite.url} into "${target}"...'@temp)
		res := os.execute('git clone --quiet --depth 1 ${suite.url} "${target}"'@temp)
		if res.exit_code != 0 {
			eprintln('git clone of ${suite.url} failed with exit code ${res.exit_code}:\n${res.output}'@temp)
			failed++
		}
	}
	if failed > 0 {
		eprintln('${failed} of ${c_suites.len} test suites could not be downloaded'@temp)
		exit(1)
	}
	println('All ${c_suites.len} JSON test suites downloaded to "${testdata_dir}"'@temp)
}
