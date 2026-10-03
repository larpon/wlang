$import './test_modules/strconstintermod' as strconstintermod

c_local_sep :: '-'

fn test_string_inter_at_comptime_module_const() {
	qualified :: '${strconstintermod.c_name}${strconstintermod.c_sep}${strconstintermod.c_name}'@comptime
	assert qualified == 'w/w'

	mixed :: '${strconstintermod.c_name}${c_local_sep}${strconstintermod.c_name}'@comptime
	assert mixed == 'w-w'
}
