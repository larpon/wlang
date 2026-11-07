// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENCE
$import mem

@[inline]
fn min(a int, b int, c int) int {
	m := a
	if b < m {
		m = b
	}
	if c < m {
		m = c
	}
	return m
}

@[inline]
fn max2(a int, b int) int {
	if a < b {
		return b
	}
	return a
}

@[inline]
fn min2(a int, b int) int {
	if a < b {
		return a
	}
	return b
}

@[inline]
fn abs2(a int, b int) int {
	if a < b {
		return b - a
	}
	return a - b
}

// levenshtein_distance uses the Levenshtein Distance algorithm to calculate
// the distance between between two strings `a` and `b` (lower is closer).
pub fn levenshtein_distance(a string, b string) int {
	if a.len == 0 {
		return int(b.len)
	}
	if b.len == 0 {
		return int(a.len)
	}
	if a == b {
		return 0
	}
	a_len :: int(a.len)
	b_len :: int(b.len)
	row := []int{len: a_len + 1}
	defer {
		row.free()
	}
	for i in 0..row.len {
		row[i] = i
	}
	for i := 1; i < b_len + 1; i++ {
		prev := i
		for j := 1; j < a_len + 1; j++ {
			current := row[j - 1] // match
			if b[i - 1] != a[j - 1] {
				// insertion, substitution, deletion
				current = min(row[j - 1] + 1, prev + 1, row[j] + 1)
			}
			row[j - 1] = prev
			prev = current
		}
		row[a_len] = prev
	}
	return row[a_len]
}

// levenshtein_distance_percentage uses the Levenshtein Distance algorithm to calculate how similar two strings are as a percentage (higher is closer).
pub fn levenshtein_distance_percentage(a string, b string) f32 {
	d := levenshtein_distance(a, b)
	l := if a.len >= b.len { a.len } else { b.len }
	return (1.00 - f32(d) / f32(l)) * 100.00
}

// dice_coefficient implements the Sørensen–Dice coefficient.
// It finds the similarity between two strings, and returns a coefficient
// between 0.0 (not similar) and 1.0 (exact match).
pub fn dice_coefficient(s1 string, s2 string) f32 {
	if s1.len == 0 || s2.len == 0 {
		return 0.0
	}
	if s1 == s2 {
		return 1.0
	}
	if s1.len < 2 || s2.len < 2 {
		return 0.0
	}
	a := if s1.len > s2.len { s1 } else { s2 }
	b := if a == s1 { s2 } else { s1 }
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	alloc := arena.allocator()
	first_bigrams := #[string]int{@allocator: alloc}
	for i in 0..int(a.len) - 1 {
		bigram := a.substr(i, i + 2, alloc)
		q :: if bigram in first_bigrams { first_bigrams[bigram] + 1 } else { 1 }
		first_bigrams[bigram] = q
	}
	intersection_size := 0
	for i in 0..int(b.len) - 1 {
		bigram :: b.substr(i, i + 2, alloc)
		count :: if bigram in first_bigrams { first_bigrams[bigram] } else { 0 }
		if count > 0 {
			first_bigrams[bigram] = count - 1
			intersection_size++
		}
	}
	return (2.0 * f32(intersection_size)) / (f32(a.len) + f32(b.len) - 2)
}

// hamming_distance uses the Hamming Distance algorithm to calculate
// the distance between two strings `a` and `b` (lower is closer).
pub fn hamming_distance(a string, b string) int {
	if a.len == 0 && b.len == 0 {
		return 0
	}
	match_len :: min2(int(a.len), int(b.len))
	diff_count := abs2(int(a.len), int(b.len))
	for i in 0..match_len {
		if a[i] != b[i] {
			diff_count++
		}
	}
	return diff_count
}

// hamming_similarity uses the Hamming Distance algorithm to calculate the distance between two strings `a` and `b`.
// It returns a coefficient between 0.0 (not similar) and 1.0 (exact match).
pub fn hamming_similarity(a string, b string) f32 {
	l := max2(int(a.len), int(b.len))
	if l == 0 {
		// Both are empty strings, should return 1.0
		return 1.0
	}
	d := hamming_distance(a, b)
	return 1.00 - f32(d) / f32(l)
}

// jaro_similarity uses the Jaro Distance algorithm to calculate
// the distance between two strings `a` and `b`.
// It returns a coefficient between 0.0 (not similar) and 1.0 (exact match).
pub fn jaro_similarity(a string, b string) f64 {
	a_len := int(a.len)
	b_len := int(b.len)
	if a_len == 0 && b_len == 0 {
		// Both are empty strings, should return 1.0
		return 1.0
	}
	if a_len == 0 || b_len == 0 {
		return 0
	}

	// Maximum distance upto which matching is allowed
	match_distance := max2(a_len, b_len) / 2 - 1

	a_matches := []bool{len: a_len}
	b_matches := []bool{len: b_len}
	defer {
		a_matches.free()
		b_matches.free()
	}
	matches := 0
	transpositions := 0.0

	// Traverse through the first string
	for i in 0..a_len {
		start :: max2(0, i - match_distance)
		end :: min2(b_len, i + match_distance + 1)
		for k in start..end {
			// If there is a match
			if b_matches[k] {
				continue
			}
			if a[i] != b[k] {
				continue
			}
			a_matches[i] = true
			b_matches[k] = true
			matches++
			break
		}
	}
	// If there is no match
	if matches == 0 {
		return 0
	}
	k := 0
	// Count number of occurrences where two characters match but
	// there is a third matched character in between the indices
	for i in 0..a_len {
		if !a_matches[i] {
			continue
		}
		// Find the next matched character in second string
		for !b_matches[k] {
			k++
		}
		if a[i] != b[k] {
			transpositions++
		}
		k++
	}
	transpositions /= 2
	return (matches / f64(a_len) + matches / f64(b_len) + (matches - transpositions) / matches) / 3
}

// jaro_winkler_similarity uses the Jaro Winkler Distance algorithm to calculate
// the distance between two strings `a` and `b`.
// It returns a coefficient between 0.0 (not similar) and 1.0 (exact match).
// The scaling factor(`p=0.1`) in Jaro-Winkler gives higher weight to prefix
// similarities, making it especially effective for cases where slight misspellings
// or prefixes are common.
pub fn jaro_winkler_similarity(a string, b string) f64 {
	// Maximum of 4 characters are allowed in prefix
	lmax :: min2(4, min2(int(a.len), int(b.len)))
	l := 0
	for i in 0..lmax {
		if a[i] == b[i] {
			l++
		}
	}
	js := jaro_similarity(a, b)
	// select a multiplier (Winkler suggested p=0.1) for the relative importance of the prefix for the word similarity
	p :: 0.1
	ws :: js + f64(l) * p * (1 - js)
	return ws
}

pub c_approx_pattern_max :: 64 // max bytes of `approx_index` pattern

// approx_index returns the end (exclusive) of the first part of `text` that is at most `max_edits` edits
// (inserted, left out or changed bytes) away from `pattern`, or `-1`.
// approx_index ignores ASCII case.
pub fn approx_index(pattern string, text string, max_edits int) int {
	pattern_len := int(pattern.len)
	if pattern_len > c_approx_pattern_max {
		pattern_len = c_approx_pattern_max
	}
	col := [c_approx_pattern_max + 1]int{}
	for i in 0..pattern_len + 1 {
		col[i] = i
	}
	if col[pattern_len] <= max_edits {
		return 0
	}
	for j in 0..int(text.len) {
		text_byte :: text.at(j).to_lower()
		diag := col[0] // match can start anywhere
		for i in 1..pattern_len + 1 {
			up :: col[i]
			cost :: if pattern.at(i - 1).to_lower() == text_byte { 0 } else { 1 }
			col[i] = min(diag + cost, up + 1, col[i - 1] + 1)
			diag = up
		}
		if col[pattern_len] <= max_edits {
			return j + 1
		}
	}
	return -1
}
