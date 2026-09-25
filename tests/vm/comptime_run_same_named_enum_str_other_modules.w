$import './test_modules/samenameenuma' as samenameenuma
$import './test_modules/samenameenumb' as samenameenumb

fn pick() string {
	b := samenameenumb.first()
	return '${samenameenuma.kind_of(0).str()} ${b.str()}'
}

c_picked :: $run pick()

fn main() {
	assert c_picked == '.nil .key_nil'
}
