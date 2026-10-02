$import './test_modules/orinitmod' as orinitmod

fn main() {
	assert orinitmod.found == 'found'
	assert orinitmod.missing == 'default'
	println('${orinitmod.found} ${orinitmod.missing}')
}
