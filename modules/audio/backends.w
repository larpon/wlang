// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

// All backends. Backends loads used libraries at run time.
// Use `-d audio_backend=<name>` to explicitly make just `<name>` available/default backend.
//
// The following sound libs/layers need the C backend:
// WASAPI, DirectSound, Core Audio, AAudio, OpenSL ES, JACK and Emscripten
//
// The following sound libs/layers can run on all W backends (without threads via `Device.pump`):
// PulseAudio, ALSA, OSS, sndio, audio(4) and WinMM run on all W backends.

c_no_backend_msg :: $if @backend.c {
	'audio: no OS audio backend is compiled for this OS'
} $else {
	'audio: no OS audio backend for this OS on this W backend, try `-b c`, use `backends: [.null]` for no sound'
}
$load './backend_null.w'
$if !@backend.c {
	$load './c_call.w'
}

// `Device.pump` / no thread capable read and write backends
$if @os.windows {
	$load './backend_winmm.w'
} $else $if @os.linux {
	$load './backend_pulseaudio.w'
	$load './backend_alsa.w'
	$load './backend_oss.w'
} $else $if @os.freebsd {
	$load './backend_oss.w'
	$load './backend_sndio.w'
} $else $if @os.openbsd {
	$load './backend_sndio.w'
	$load './backend_audio4.w'
} $else $if @os.netbsd {
	$load './backend_audio4.w'
}

// Needs C backend + C shims or OS threads that call into W
$if @backend.c {
	$if @os.windows {
		$load './backend_wasapi.w'
		$load './backend_dsound.w'
	} $else $if @os.macos {
		$load './backend_coreaudio.w'
	} $else $if @os.android {
		$load './backend_aaudio.w'
		$load './backend_opensl.w'
	} $else $if @os.linux {
		$load './backend_jack.w'
	} $else $if @os.wasm32_emcc {
		$load './backend_emscripten.w'
	}
}
$if @os.wasi {
	$load './backend_webaudio.w'
}

// backend_vtable returns vtable of `kind`, or a vtable with an empty `name` if `kind` is not compiled.
fn backend_vtable(kind BackendKind) BackendVTable {
	if kind == .null {
		return null_backend()
	}
	$if @os.windows {
		if kind == .winmm {
			return winmm_backend()
		}
	} $else $if @os.linux {
		if kind == .pulseaudio {
			return pulseaudio_backend()
		}
		if kind == .alsa {
			return alsa_backend()
		}
		if kind == .oss {
			return oss_backend()
		}
	} $else $if @os.freebsd {
		if kind == .oss {
			return oss_backend()
		}
		if kind == .sndio {
			return sndio_backend()
		}
	} $else $if @os.openbsd {
		if kind == .sndio {
			return sndio_backend()
		}
		if kind == .audio4 {
			return audio4_backend()
		}
	} $else $if @os.netbsd {
		if kind == .audio4 {
			return audio4_backend()
		}
	}
	$if @backend.c {
		$if @os.windows {
			if kind == .wasapi {
				return wasapi_backend()
			}
			if kind == .dsound {
				return dsound_backend()
			}
		} $else $if @os.macos {
			if kind == .coreaudio {
				return coreaudio_backend()
			}
		} $else $if @os.android {
			if kind == .aaudio {
				return aaudio_backend()
			}
			if kind == .opensl {
				return opensl_backend()
			}
		} $else $if @os.linux {
			if kind == .jack {
				return jack_backend()
			}
		} $else $if @os.wasm32_emcc {
			if kind == .emscripten {
				return emscripten_backend()
			}
		}
	}
	$if @os.wasi {
		if kind == .webaudio {
			return webaudio_backend()
		}
	}
	return BackendVTable{}
}

// default_backends returns OS backends in the same order `new_context` also use. The result is allocated via `a`.
// NOTE: `null` backend is not a default. Request it explicitly via `new_context(backends: [.null])`
pub fn default_backends(a mem.Allocator) []BackendKind {
	alloc :: __pick_allocator(a, context.@allocator)
	out := []BackendKind{@allocator: alloc}
	$if @d.audio_backend {
		name :: @d.audio_backend
		for kind in [15]BackendKind{
			.wasapi, .dsound, .winmm, .coreaudio, .sndio,
			.audio4, .oss, .pulseaudio, .alsa, .jack,
			.aaudio, .opensl, .webaudio, .emscripten, .null,
		} {
			if backend_vtable(kind).name == name {
				out << kind
			}
		}
		return out
	}
	for kind in [14]BackendKind{
		.wasapi, .dsound,
		.winmm, .coreaudio,
		.sndio, .audio4,
		.oss, .pulseaudio,
		.alsa, .jack,
		.aaudio, .opensl,
		.webaudio, .emscripten,
	} {
		$if @os.linux {
			if kind == .oss {
				continue
			}
		}
		if backend_vtable(kind).name != '' {
			out << kind
		}
	}
	$if @os.linux {
		// OSS is the last resort (suffocation - no breathing) on Linux, after PulseAudio, ALSA and JACK
		if backend_vtable(.oss).name != '' {
			out << .oss
		}
	}
	return out
}

// is_backend_enabled returns `true` if `kind` is compiled in/available as an option.
pub fn is_backend_enabled(kind BackendKind) bool {
	return kind == .custom || backend_vtable(kind).name != ''
}
