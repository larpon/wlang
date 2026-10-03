fn compute_bits() int {
	return 64
}

pub bits_ :: compute_bits()
// bytes_ reads `bits_`, which runs code to initialize
pub bytes_ :: bits_ / 8
