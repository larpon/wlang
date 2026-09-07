$import './test_modules/ownmod' as ownmod

fn main() {
	ownmod.new_counter().inc()
}
