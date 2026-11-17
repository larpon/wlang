// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
#include <android/log.h>
#include <pthread.h>
#include <stdint.h>
#include <stddef.h>

#define W_ANDROID_LOG_STR(x) #x
#define W_ANDROID_LOG_NAME(x) W_ANDROID_LOG_STR(x)
#ifdef APPNAME
#define W_ANDROID_LOG_TAG W_ANDROID_LOG_NAME(APPNAME)
#else
#define W_ANDROID_LOG_TAG "W"
#endif

#define W_ANDROID_LOG_LINE_MAX 1024 // split lines longer than this size (`logcat` cuts entries at ~4 KB)

typedef struct {
	pthread_mutex_t mutex;
	size_t len;
	char line[W_ANDROID_LOG_LINE_MAX + 1];
} w_android_log_stream;

static w_android_log_stream w_android_log_streams[2] = {
	{ PTHREAD_MUTEX_INITIALIZER, 0, { 0 } },
	{ PTHREAD_MUTEX_INITIALIZER, 0, { 0 } },
};

static inline void w_android_log_write_line(w_android_log_stream* stream) {
	int prio = stream == &w_android_log_streams[1] ? ANDROID_LOG_ERROR : ANDROID_LOG_INFO;
	stream->line[stream->len] = 0;
	__android_log_write(prio, W_ANDROID_LOG_TAG, stream->line);
	stream->len = 0;
}

static inline void w_android_log_write(int32_t fd, const void* buf, size_t len) {
	w_android_log_stream* stream = &w_android_log_streams[fd == 2 ? 1 : 0];
	const uint8_t* bytes = (const uint8_t*)buf;
	pthread_mutex_lock(&stream->mutex);
	for (size_t i = 0; i < len; i++) {
		if (bytes[i] == '\n') {
			w_android_log_write_line(stream);
			continue;
		}
		if (stream->len == W_ANDROID_LOG_LINE_MAX) {
			w_android_log_write_line(stream);
		}
		stream->line[stream->len++] = (char)bytes[i];
	}
	pthread_mutex_unlock(&stream->mutex);
}

__attribute__((destructor)) static void w_android_log_flush(void) {
	for (int i = 0; i < 2; i++) {
		pthread_mutex_lock(&w_android_log_streams[i].mutex);
		if (w_android_log_streams[i].len > 0) {
			w_android_log_write_line(&w_android_log_streams[i]);
		}
		pthread_mutex_unlock(&w_android_log_streams[i].mutex);
	}
}
