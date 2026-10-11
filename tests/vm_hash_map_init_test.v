import w.vm
import w.asserts

const m = &vm.Memory{}

fn test_map_init_and_read() {
	cases := {
		// TODO: '{}': Should error
		'mm := #{1: 2, 3: 4, 5: 6}; mm[3]':           m.make_value(4)
		'mm := #{1: 2 + 3, 4: 5 * 6}; mm[4]':         m.make_value(30)
		'mm := #{1: 2, 2: 3}; mm[2]':                 m.make_value(3)
		'mm := #{1 + 1: 2 * 2, 3 + 3: 4 * 4}; mm[6]': m.make_value(16)
		'#{7: 70, 8: 80}[8]':                         m.make_value(80)
		// TODO: '{1 + 1: 2 * 2, 3 + 3: 4 * 4}' (brace map without `#`) correctly gives an error, but it is not checked anywhere??
	}
	asserts.expect_last_popped_value(cases)!
}

fn test_empty_map_literal_is_rejected() {
	cases := {
		'#{}': asserts.ErrorMatch{
			error:   '<memory>:1:1: error: (expr.v:1967) initialization of empty maps are not allowed. Use #[<type>]<type>{} instead
#{}
~~~'
			pass_at: 80
		}
	}
	asserts.expect_errors(cases)!
}

fn test_map_write_overwrite_len() {
	cases := {
		'mm := #{1: 10}; mm[1] = 99; mm[1]':         m.make_value(99)
		'mm := #{1: 10, 2: 20}; mm[3] = 30; mm[3]':  m.make_value(30)
		'mm := #{1: 10, 2: 20}; mm.len':             m.make_value(2)
		'mm := #{1: 10, 2: 20}; mm[3] = 30; mm.len': m.make_value(3)
		'mm := #[int]int{}; mm.len':                 m.make_value(0)
		'mm := #{1: 10}; mm[42]':                    m.make_value(0) // missing -> default // TODO: should error or be like V: `if v := m['missing'] {}` ...
	}
	asserts.expect_last_popped_value(cases)!
}

fn test_map_string_keys() {
	cases := {
		'mm := #{"a": 1, "b": 2}; mm["b"]':               m.make_value(2)
		'mm := #{"a": 1, "b": 2}; mm["b"] = 22; mm["b"]': m.make_value(22)
		'mm := #{"a": 1, "b": 2}; mm["zzz"]':             m.make_value(0)
		'k := "o"; #{"one": 1, "two": 2}["\${k}ne"]':     m.make_value(1)
	}
	asserts.expect_last_popped_value(cases)!
}

fn test_map_custom_allocator() {
	cases := {
		'm := #[int]int{@allocator: mem.default_allocator()}; m[1] = 5; m[1]':                                   m.make_value(5)
		'ar := mem.make_arena(u64(1048576)); m := #[string]int{@allocator: ar.allocator()}; m["k"] = 9; m["k"]': m.make_value(9)
	}
	asserts.expect_last_popped_value(cases)!
}

fn test_map_in_and_delete() {
	cases := {
		'm := #{1: 10, 2: 20}; 1 in m':                    m.make_value(true)
		'm := #{1: 10, 2: 20}; 99 in m':                   m.make_value(false)
		'm := #{1: 10, 2: 20}; 99 !in m':                  m.make_value(true)
		'm := #{1: 10, 2: 20}; 1 !in m':                   m.make_value(false)
		'm := #{1: 10, 2: 20}; m.delete(1); m.len':        m.make_value(1)
		'm := #{1: 10, 2: 20}; m.delete(1); 1 in m':       m.make_value(false)
		'm := #{1: 10, 2: 20}; m.delete(1); 2 in m':       m.make_value(true)
		'm := #{"a": 1, "b": 2}; "b" in m':                m.make_value(true)
		'm := #{"a": 1, "b": 2}; "z" in m':                m.make_value(false)
		'm := #{"a": 1, "b": 2}; m.delete("a"); "a" in m': m.make_value(false)
		'm := #{"a": 1, "b": 2}; m.delete("a"); m.len':    m.make_value(1)
		'a := #{1: 10}; m := #{10: 100}; a[1] in m':       m.make_value(true)
		'a := #{1: 99}; m := #{10: 100}; a[1] in m':       m.make_value(false)
		'a := #{1: 10}; m := #{10: 100}; a[1] !in m':      m.make_value(false)
		'a := #{"x": "y"}; m := #{"y": 1}; a["x"] in m':   m.make_value(true)
	}
	asserts.expect_last_popped_value(cases)!
}

fn test_map_nested_containers() {
	cases := {
		'mm := #{1: [10, 20, 30]}; v := mm[1]; v[1]':      m.make_value(20)
		'mm := #{7: [100, 200]}; v := mm[7]; v[0] + v[1]': m.make_value(300)
		'mm := #{1: #{2: 3}}; inner := mm[1]; inner[2]':   m.make_value(3)
		'aa := [#{1: 10}, #{2: 20}]; m0 := aa[0]; m0[1]':  m.make_value(10)
		'aa := [#{1: 10}, #{2: 20}]; m1 := aa[1]; m1[2]':  m.make_value(20)
	}
	asserts.expect_last_popped_value(cases)!
}
