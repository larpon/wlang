// Test imported module (`dosdatemod`) that has `$import time.dos` and `time` is also imported here...
$import time
$import './test_modules/dosdatemod' as dosdatemod

fn packed() u16 {
	return dosdatemod.packed_date(1995, 9, 10)
}

date :: $run packed()

fn test_import_dotted_module_path_in_module() {
	sw := time.new_stopwatch()
	assert date == u16(7978)
	assert sw.elapsed() >= time.Duration(0)
}
