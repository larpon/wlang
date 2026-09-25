$import './test_modules/modifyifmod' as modifyifmod

fn main() {
	assert modifyifmod.pick(5) == 5
}
