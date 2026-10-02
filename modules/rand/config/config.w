// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

$import mem
$import rand.seed

// PRNGConfigStruct is a configuration struct for creating a new instance of the default RNG.
// Note that the RNGs may have a different number of u32s required for seeding. The default
// generator WyRand used 64 bits, ie. 2 u32s so that is the default. In case your desired generator
// uses a different number of u32s, use the `seed.time_seed_array()` method with the correct
// number of u32s.
@[params]
pub struct PRNGConfigStruct {
	seed_     []u32 = seed.time_seed_array(2)
	allocator mem.Allocator
}

// Configuration struct for generating normally distributed floats. The default value for
// `mu` is 0 and the default value for `sigma` is 1.
@[params]
pub struct NormalConfigStruct {
	mu    f64 = 0.0
	sigma f64 = 1.0
}

// Configuration struct for the shuffle functions.
// The start index is inclusive and the end index is exclusive.
// Set the end to 0 to shuffle until the end of the array.
@[params]
pub struct ShuffleConfigStruct {
	start int
	end   int
}

// validate_for is a helper function for validating the configuration struct for the given array.
pub fn (config_ ShuffleConfigStruct) validate_for(a []$T) ! {
	if config_.start < 0 || config_.start >= a.len {
		return error("argument 'config.start' must be in range [0, a.len)")
	}
	if config_.end < 0 || config_.end > a.len {
		return error("argument 'config.end' must be in range [0, a.len]")
	}
	if config_.end != 0 && config_.end <= config_.start {
		return error("argument 'config.end' must be greater than 'config.start'")
	}
}
