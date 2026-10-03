fn kind_of(x $T) string {
	$if $typeof(T).name == 'int' {
		return 'int'
	} $else $if $typeof(T).name == 'bool' {
		return 'bool'
	} $else {
		return 'other'
	}
}
