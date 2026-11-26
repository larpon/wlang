// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// SDL's Java (`SDLActivity.getMainFunction`) looks up `SDL_main` in `libmain.so` and runs it on SDL's thread.
// `__w_main` runs `main` of the W program, built as a shared library.
extern int __w_main(int argc, char **argv);

__attribute__((visibility("default"))) int SDL_main(int argc, char *argv[]) {
	return __w_main(argc, argv);
}
