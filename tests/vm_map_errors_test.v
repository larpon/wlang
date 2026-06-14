import w.asserts { ErrorMatch }
import w.vm

const m = &vm.Memory{}

fn test_map_init_params_are_rejected() {
	cases := {
		'#[int]int{len: 3}': ErrorMatch{
			error:   '<memory>:1:1: error: explicit "#[K]V{}" map init only accepts `allocator:` (not `len:`); V supports no map init parameters
#[int]int{len: 3}
~~~~~~~~~~~~~'
			pass_at: 88
		}
	}
	asserts.expect_errors(cases)!
}

fn test_map_method_shadowing_builtin_rejected() {
	cases := {
		'fn (m #[int]int) delete(k int) {}\nfn main() { m := #{1: 10}; x := m.len }': ErrorMatch{
			error:   '<memory>:1:1: error: method "delete" on `#[int]int` shadowing of builtin method `map.delete` is not allowed
fn (m #[int]int) delete(k int) {}
~~'
			pass_at: 80
		}
	}
	asserts.expect_errors(cases)!
}

fn test_map_in_operator_on_non_map_rejected() {
	cases := {
		'fn main() { a := [1, 2, 3]; b := 2 in a }': ErrorMatch{
			error:   '<memory>:1:36: error: the `in` operator is only supported for map membership tests (`<key> in <map>`), and not inside `if`/`for` conditions
fn main() { a := [1, 2, 3]; b := 2 in a }
                                   ~~'
			pass_at: 80
		}
	}
	asserts.expect_errors(cases)!
}

fn test_map_reference_values_rejected() {
	cases := {
		'fn main() { x := 1; m := #{1: &x} }': ErrorMatch{
			error:   '<memory>:1:26: error: (rewrite_map.v:285) map values of reference type ("&int") are not supported
fn main() { x := 1; m := #{1: &x} }
                         ~'
			pass_at: 88
		}
	}
	asserts.expect_errors(cases)!
}
