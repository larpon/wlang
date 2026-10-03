$import './test_modules/samenameenuma' as samenameenuma
$import './test_modules/samenameenumb' as samenameenumb

fn pick() string {
	b := samenameenumb.first()
	return '${samenameenuma.kind_of(0).str()} ${b.str()}'
}

c_picked :: $run pick()

fn test_comptime_run_same_named_enum_str_other_modules() {
	assert c_picked == '.nil .key_nil'
}
