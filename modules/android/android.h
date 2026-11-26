// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <android/native_activity.h>
#include <android/looper.h>
#include <android/input.h>
#include <android/asset_manager.h>
#include <android/configuration.h>
#include <android/log.h>

// W exports implementing `ANativeActivityCallbacks`. See `android.w` for W side
#define w_android_callback_on_start() ((void*)w_android_on_start)
#define w_android_callback_on_resume() ((void*)w_android_on_resume)
#define w_android_callback_on_save_instance_state() ((void*)w_android_on_save_instance_state)
#define w_android_callback_on_pause() ((void*)w_android_on_pause)
#define w_android_callback_on_stop() ((void*)w_android_on_stop)
#define w_android_callback_on_destroy() ((void*)w_android_on_destroy)
#define w_android_callback_on_window_focus_changed() ((void*)w_android_on_window_focus_changed)
#define w_android_callback_on_native_window_created() ((void*)w_android_on_native_window_created)
#define w_android_callback_on_native_window_resized() ((void*)w_android_on_native_window_resized)
#define w_android_callback_on_native_window_redraw_needed() ((void*)w_android_on_native_window_redraw_needed)
#define w_android_callback_on_native_window_destroyed() ((void*)w_android_on_native_window_destroyed)
#define w_android_callback_on_input_queue_created() ((void*)w_android_on_input_queue_created)
#define w_android_callback_on_input_queue_destroyed() ((void*)w_android_on_input_queue_destroyed)
#define w_android_callback_on_content_rect_changed() ((void*)w_android_on_content_rect_changed)
#define w_android_callback_on_configuration_changed() ((void*)w_android_on_configuration_changed)
#define w_android_callback_on_low_memory() ((void*)w_android_on_low_memory)
#define w_android_main_thread_start() ((void*)w_android_main_thread)

// calls of JNI fn table entries `f`, the letters after `w_android_jni_` are return and parameter types,
// `i` is a 32 bit int, `p` a pointer, `u` an unsigned 8 bit int and `v` void
#define w_android_jni_ippp(f, a, b, c) (((int32_t (*)(void*, void*, void*))(f))(a, b, c))
#define w_android_jni_ip(f, a) (((int32_t (*)(void*))(f))(a))
#define w_android_jni_ipppi(f, a, b, c, d) (((int32_t (*)(void*, void*, void*, int32_t))(f))(a, b, c, d))
#define w_android_jni_ppp(f, a, b) (((void* (*)(void*, void*))(f))(a, b))
#define w_android_jni_ppppp(f, a, b, c, d) (((void* (*)(void*, void*, void*, void*))(f))(a, b, c, d))
#define w_android_jni_vpppp(f, a, b, c, d) (((void (*)(void*, void*, void*, void*))(f))(a, b, c, d))
#define w_android_jni_vpp(f, a, b) (((void (*)(void*, void*))(f))(a, b))
#define w_android_jni_vp(f, a) (((void (*)(void*))(f))(a))
#define w_android_jni_up(f, a) (((uint8_t (*)(void*))(f))(a))
