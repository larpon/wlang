$import mem
$import strconv as sc
$import time.dos as packed

fn test_import_module_with_as_alias() {
	a :: mem.default_allocator()
	assert sc.dec_digits(1234) == 4
	r :: sc.ParseUintResult{
		value: 42
	}
	assert r.value == 42
	s :: sc.f64_to_str_l(1.5, a)
	assert s == '1.5'
	a.free(s.str)
	date :: packed.make_date(2026, 8, 18)
	assert packed.date_year(date) == 2026
	assert packed.date_month(date) == 8
	assert packed.date_day(date) == 18
}
