pub fn probe(v $T) string {
	ti := $typeof(T)
	return ti.name
}

pub fn probe_guarded(v $T) string
$modify {
	ti := $typeof(T)
	if ti.name.starts_with('&') {
		$error('probe_guarded: `T` must not be a reference type')
		return false
	}
	return true
} {
	bt := $typeof(T)
	return bt.name
}

pub fn probe_str(v $T) string {
	ti := $typeof(T)
	return '${ti.kind.str()} ${ti.name}'
}
