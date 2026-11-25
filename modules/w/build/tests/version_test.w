$import w.build

fn test_is_version() {
	assert build.is_version('2.1')
	assert build.is_version('26.0.2')
	assert !build.is_version('latest')
	assert !build.is_version('1')
	assert !build.is_version('1.2.3.4')
}

fn test_sort_versions() {
	names := ['9.0.0', 'debian', '33.0.2', '29.0.3', 'android-S']
	build.sort_versions(&names)
	assert names == ['33.0.2', '29.0.3', '9.0.0', 'android-S', 'debian']
}
