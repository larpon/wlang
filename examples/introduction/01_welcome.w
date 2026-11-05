// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Welcome to W!
//
// W is a strongly typed, manually memory managed programming language.
//
// `wlang run examples/introduction/01_welcome.w`

// CelestialBody represents the data needed to describe a celestial body.
struct CelestialBody {
	name     string
	moons    int
	distance f64 // astronomical units / AU
}

// `$run` calls `solar_system()` at *compile time* and thus embeds the returned value as static data in the program.
// `celestial_bodies` is a constant, static / fixed-size array, it needs no heap memory and there's nothing to `free`.
celestial_bodies :: $run solar_system()

fn main() {
	language :: 'W' // `::` declares a *constant*

	year := 2024 // `:=` declares a *variable*
	year++ // syntactic sugar for `year = year + 1`

	sun_au :f64: 1.0 // `:<type>:` declares a *typed constant*

	// String interpolation `${...}` can have allocators associated via trailing `@<shorthand>` or `@(<allocator>)`.
	// We use a temporary `@temp` allocator for the dynamic string. Temporary allocations are freed by W at the end of `main`
	println('Welcome to ${language}, ${year} edition, ~${sun_au} AU from the sun!'@temp)

	total := 0
	for b in celestial_bodies {
		// Uh-oh, careful, the returned `string` from `describe` was implicitly allocated by the default `context.@allocator` ...
		// NOTE: Read more about handling memory with W in the docs
		text := b.describe()
		defer {
			// ... so it needs to be freed by that same allocator, to make the program free of memory leaks
			context.@allocator.free(text.str)
		}
		println(text)
		total += b.moons
	}
	println('${celestial_bodies.len} celestial bodies with ${total} moons in total'@temp)

	// Builtin maps are declared as `#[<key type>]<value type>`, maps (and dynamic arrays) are *always* allocated on the heap
	moon_status := #[string]string{}
	defer {
		moon_status.free()
	}
	for b in celestial_bodies {
		// Values built with `@temp` need no `free`, W frees the temporary allocator after `main`
		// or when `context.temp_allocator.reset()/.free()` is called
		moon_status[b.name] = if b.has_moons() { 'has ${b.moons} moon(s)'@temp } else { 'has no moons' }
	}
	println('Jupiter ${moon_status['Jupiter']} and Venus ${moon_status['Venus']}'@temp)

	// Range (`[min..max)`) count from the start value up to, but not including, the end
	for i in 1..4 {
		println('countdown: ${4 - i}'@temp)
	}

	// `$if` selects code at compile time
	$if @os.linux {
		println('compiled for Linux')
	} $else $if @os.windows {
		println('compiled for Windows')
	} $else {
		println('compiled for unknown OS')
	}
}

// solar_system returns well-known celestial bodies ordered by their distance from the sun.
// NOTE: how this function is executed above via `$run` at *compile time* so the returned value is a
// static, fixed-size array ready to be used at *runtime*.
fn solar_system() [11]CelestialBody {
	bodies := [11]CelestialBody{
		CelestialBody{name: 'Jupiter', moons: 115, distance: 5.2},
		CelestialBody{name: 'Mercury', moons: 0, distance: 0.39},
		CelestialBody{name: 'Pluto', moons: 5, distance: 39.48},
		CelestialBody{name: 'Earth', moons: 1, distance: 1.0},
		CelestialBody{name: 'Neptune', moons: 16, distance: 30.07},
		CelestialBody{name: 'Venus', moons: 0, distance: 0.72},
		CelestialBody{name: 'Saturn', moons: 293, distance: 9.54},
		CelestialBody{name: 'Ceres', moons: 0, distance: 2.77},
		CelestialBody{name: 'Orcus', moons: 1, distance: 39.17},
		CelestialBody{name: 'Mars', moons: 2, distance: 1.52},
		CelestialBody{name: 'Uranus', moons: 29, distance: 19.19},
	}

	// insertion sort, closest first
	for i in 1..bodies.len {
		body :: bodies[i]
		j := i
		for j > 0 && bodies[j - 1].distance > body.distance {
			bodies[j] = bodies[j - 1]
			j--
		}
		bodies[j] = body
	}
	return bodies
}

// has_moons returns `true` if the celestial body has 1 or more moons.
fn (b &CelestialBody) has_moons() bool {
	return b.moons > 0
}

// describe returns a `string` description of the celestial body, allocated via `context.@allocator`.
fn (b &CelestialBody) describe() string {
	// Interpolation format specifiers:
	//  `:-7s`  left  align, 7 columns
	//  `:5.2f` right align, 2 decimals
	//  `:3d`   right align, 3 columns
	return '${b.name:-7s} is ${b.distance:5.2f} AU from the sun and has ${b.moons:3d} moon(s)'
}
