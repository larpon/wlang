$import encoding.toml

fn test_spaced_keys() {
	str_value := 'W rocks!'
	toml_txt := '
	  "o"   .   	pq  .  r     =    "Yuk"

[[ a . "b.c" ]]
	d . e = "W rocks!"

[ tube . test . "test.test" ]
	 h  .	"i.j."  .   "k"  =   	 "Cryptic"
'
	toml_doc := toml.parse_text(toml_txt) or { panic(err.msg()) }
	value := toml_doc.value('a."b.c"[0].d.e')
	assert value == toml.to_any(str_value)
	assert value.string() == str_value
	assert toml_doc.value('"o".pq.r').string() == 'Yuk'
	assert toml_doc.value('tube.test."test.test".h."i.j."."k"').string() == 'Cryptic'
}
