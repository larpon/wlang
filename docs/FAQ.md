# Frequently Asked Questions

Q: What is this?
A: This project is the implementation of the W programming language (W files ending in .w).
   It is implemented in the [V programming language](https://github.com/vlang/v) (vlang, files ending in .v).
   W was born from a complete [Monkey programming language](https://monkeylang.org/) (monkeylang) implementation,
   that, at some point, transformed into what it is today. W's syntax is inspired by Jai, V and Go.

Q: Is W just V with allocators?
A: Not quite. W is in many ways inspired by V syntactically, but have more differences to V than what first meets the eye:
   * W try to avoid having unreachable leaking internal/generated code constructs
   * W use manual memory management and does not ship a garbage collector per default (one can be hooked up via a custom allocator)
   * W has no `module` keyword
   * W has no sumtypes and thus no unwrapping. If you need them use a "tagged union" like you would in C.
   * W can `$run` const W code at compile time (like Jai, but without using LLVM)
     **UPDATE** 2026-12: It looks like V now has compile time execution capabilities as well
   * W can `$load` and inject W `$code` at compile time
   * W has a smaller (and slowly differing) standard library
   * W has no `unsafe {}`
   * W is slightly more focused on game development over general purpose programming
   * W does not promise anything. It is a hobby project made for the joy of programming

Q: How do I write nice W code?
A: Here is a few guidelines:
   * Use `defer`. Especially when allocating memory that can be freed in the same scope.
   * Method receivers, like in Go, should almost always (99.99% of all cases) be references (`&`) which are faster.
     Even if nothing in the method body *mutate* the receiver.
   * Do not leak string interpolation and error strings. If you interpolate, make sure you use an
     allocator mechanism for it that fit the system/module you are writing `'${interp}'@(<allocator>)` or `'${interp}'@temp`.
   * Prefer short, precise, comments. Only document if your code needs a *why* - not a *what* if the code already explains itself.
   * W comment and code style guidelines:
     - W doc strings
       - Do not over-comment, keep comments small (max 2 lines, prefer 1 line) and to the point.
       - If a function/method or field is a `bool` often it makes sense to use prefix names like: `is_`, `has_`.
       - Prefer `// x returns ...` instead of, for example, `// x reports ...` in functions/methods like `fn x() bool`
       - Prefer `// x checks ...`, `// x saves ...` style comments for functions like `fn check_x()`, `fn save_x`.
       - Use "``" around valid W code constructs or valid W identifiers e.g.: `true`, `x :: 10`.
     - W code conventions
       - Constants are prefixed with `c_` (e.g., `c_frames_max`, `c_main_fn_ident`)
       - Constructors are named `make()` (value / stack-allocated) or `new()` (heap-allocated)
   * Manual memory management ergonomics are important to *users* of your code.
   * Naming things is hard. Try hard to name things so everyone understand the role, meaning and intentions.

Q: `wlang` can't find my Android SDK/NDK/JAVA_HOME?
A: Run `wlang android doctor` to see what `wlang` does, and does not, know (env variables, default paths, `PATH`, etc.).
   Set `ANDROID_SDK_ROOT`, `ANDROID_NDK_ROOT` and `JAVA_HOME` to full paths (`~` is expanded to user `$HOME`).
   If you feel confident you can use `wlang android install auto` to install and cache everything (SDK and NDK) that W
   needs to build Android apps.

Q: `wlang` can't find my Android device when deploying?
A: You [need to enable debugging](https://developer.android.com/studio/command-line/adb#Enabling) on your device.
   `wlang` uses the `adb` (SDK) tool under the hood. Check if it works with e.g. `wlang android list devices`.

Q: The Android app force closes/crashes when I start it?
A: Make sure the device has an API level >= the minimum SDK version the app is built with (`-min-sdk`, default 21).
   Connect the device and run with `-log` (`wlang -os android run -device auto -log app/`) to view device logs.
   `wlang` also dumps the device crash buffer after a run/deploy. Use `-log-clear` to clear old logs first.

Q: How do I include `.so` libraries I built myself in the Android package?
A: Use `-libs <dir>` (can be provided multiple times). Libraries need to be in a directory named after the
   architecture they are compiled for, e.g. `/tmp/libs/arm64-v8a/libfoo.so`, just like other Android build systems expects.

Q: How do I get the `mipmap-xxxhdpi` etc. launcher icons in the Android package?
A: Pass `-icon-mipmaps` (and `-icon icon.png`), the mipmaps are generated from the argument to `-icon`.
