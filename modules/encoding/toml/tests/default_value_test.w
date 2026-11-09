$import encoding.toml

c_toml_text :: '# This TOML can reflect/decode to a struct
val_string = "test"
val_bool = false
val_int = 456
val_i64 = 4567
val_u64 = 45678
val_f32 = 200.2
val_f64 = 2000.2
val_datetime = 2024-10-05 09:10:20.000
val_date = 2099-09-09
val_time = 22:22:22.222
'
c_toml_all_default_text :: '# This TOML can reflect/decode to a struct all with default values'

struct Test {
	val_string   string = 'abcd'
	val_bool     bool = true
	val_int      int = 123
	val_i64      i64 = 1234
	val_u64      u64 = 12345
	val_f32      f32 = 100.1
	val_f64      f64 = 1000.1
	val_datetime toml.DateTime = toml.DateTime{
		datetime: '1980-07-11 21:23:42.123'
	}
	val_date     toml.Date = toml.Date{
		date: '1977-07-07'
	}
	val_time     toml.Time = toml.Time{
		time: '11:11:11.111'
	}
}

fn check_has_values(t Test) {
	assert t.val_string == 'test'
	assert t.val_bool == false
	assert t.val_int == 456
	assert t.val_i64 == 4567
	assert t.val_u64 == 45678
	assert t.val_f32 == f32(200.2)
	assert t.val_f64 == 2000.2
	assert t.val_datetime == toml.DateTime{datetime: '2024-10-05 09:10:20.000'}
	assert t.val_date == toml.Date{date: '2099-09-09'}
	assert t.val_time == toml.Time{time: '22:22:22.222'}
}

fn check_default_values(t Test) {
	assert t.val_string == 'abcd'
	assert t.val_bool == true
	assert t.val_int == 123
	assert t.val_i64 == 1234
	assert t.val_u64 == 12345
	assert t.val_f32 == f32(100.1)
	assert t.val_f64 == 1000.1
	assert t.val_datetime == toml.DateTime{datetime: '1980-07-11 21:23:42.123'}
	assert t.val_date == toml.Date{date: '1977-07-07'}
	assert t.val_time == toml.Time{time: '11:11:11.111'}
}

fn test_reflect_default_values() {
	toml_has_values := toml.parse_text(c_toml_text) or { panic(err.msg()) }
	check_has_values(toml_has_values.reflect(Test{}))
	toml_all_default_values := toml.parse_text(c_toml_all_default_text) or { panic(err.msg()) }
	check_default_values(toml_all_default_values.reflect(Test{}))
}

fn test_decode_struct_default_values() {
	check_has_values(toml.decode.<Test>(c_toml_text) or { panic(err.msg()) })
	check_default_values(toml.decode.<Test>(c_toml_all_default_text) or { panic(err.msg()) })
}
