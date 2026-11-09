$import strconv
$import encoding.toml

c_toml_text :: '
modules = [ "ui", "toml" ]
errors = []

[[themes]]
name = "Dracula"
colors = [ "red", "black", "white" ]

[[themes]]
name = "Lemon"
colors = [
	"green",
	"yellow",
	[ "transparent" ]
]

[[tests]]
id = 1

[[tests]]
id = 2

[values]
nan = nan
inf = inf
test = 2
minus-inf = -inf

[[themes]]
name = "Ice"
colors = [
	"blue",
	"white"
]
'
c_toml_text_2 :: "
[defaults]
  run.flags = ['-f 1']

  [[defaults.env]]
    'RUN_PATH' = '\$OUT_PATH'
    'RUN_TIME' = 5
    'TEST_PATH' = '/tmp/test'
"

fn test_value_query_in_array() {
	toml_doc := toml.parse_text(c_toml_text) or { panic(err.msg()) }
	assert toml_doc.value('themes[0].colors[1]').string() == 'black'
	assert toml_doc.value('themes[1].colors[0]').string() == 'green'
	assert toml_doc.value('themes[1].colors[2].[0]').string() == 'transparent'
	assert toml_doc.value('modules[1]').string() == 'toml'
	assert toml_doc.value('errors[11]').default_to(toml.to_any('<none>')).string() == '<none>'
	assert toml_doc.value('themes[2].colors[0]').string() == 'blue'
}

fn test_any_value_query() {
	toml_doc := toml.parse_text(c_toml_text) or { panic(err.msg()) }
	themes := toml_doc.value('themes')
	assert themes.value('[0].colors[0]').string() == 'red'
	themes_arr := toml_doc.value('themes').array()
	assert themes_arr[0].value('colors[0]').string() == 'red'
	any_value := themes
	assert any_value.value('[1].name').string() == 'Lemon'
	any_value = any_value.value('[1]')
	assert any_value.value('name').string() == 'Lemon'
	any_value = toml_doc.value('themes').value('[1].colors').value('[1]')
	assert any_value.string() == 'yellow'
	any_value = toml_doc.value('themes[1]').value('colors[1]')
	assert any_value.string() == 'yellow'
	any_value = toml_doc.value('themes[1].colors[0]')
	assert any_value.string() == 'green'
	any_value = toml_doc.value('values')
	any_value = any_value.value('test')
	assert any_value.int() == 2
}

fn test_inf_and_nan_query() {
	toml_doc := toml.parse_text(c_toml_text) or { panic(err.msg()) }
	assert toml_doc.value('values.nan').string() == 'nan'
	assert toml_doc.value('values.inf').u64() == strconv.double_plus_infinity
	assert toml_doc.value('values.minus-inf').u64() == strconv.double_minus_infinity
}

fn test_any_value_query_2() {
	toml_doc := toml.parse_text(c_toml_text_2) or { panic(err.msg()) }
	defaults := toml_doc.value('defaults')
	assert defaults.value('run.flags[0]').string() == '-f 1'
	assert defaults.value('env[0].RUN_TIME').int() == 5
}
