$import './test_modules/strconstintermod' as strconstintermod

c_local_sep :: '-'

fn main() {
	qualified :: '${strconstintermod.c_name}${strconstintermod.c_sep}${strconstintermod.c_name}'@comptime
	assert qualified == 'w/w'

	mixed :: '${strconstintermod.c_name}${c_local_sep}${strconstintermod.c_name}'@comptime
	assert mixed == 'w-w'
}
