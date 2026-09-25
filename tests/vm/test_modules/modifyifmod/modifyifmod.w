fn threshold() int {
	return 3
}

pub fn pick(a $T) $T
$modify {
	$if threshold() > 2 {
		return true
	}
	return false
} {
	return a
}
