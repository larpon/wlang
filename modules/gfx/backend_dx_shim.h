// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Header decls for `backend_dx_shim.c`

#ifndef W_GFX_BACKEND_DX_SHIM_H
#define W_GFX_BACKEND_DX_SHIM_H

void *dx_setup(void);
void dx_shutdown(void *ctx);
void *dx_make_image(void *ctx, int w, int h, int sample_count);
void dx_discard_image(void *image);
void dx_clear(void *ctx, void *image, float r, float g, float b, float a);
void dx_resolve(void *ctx, void *image);
void dx_read_region(void *ctx, void *image, int x, int y, int w, int h, unsigned char *dst);
void dx_update_image(void *ctx, void *image, int w, int h, const unsigned char *src);
void *dx_make_buffer(void *ctx, int size, const unsigned char *data);
void dx_discard_buffer(void *buf);
void dx_update_buffer(void *buf, const unsigned char *data, int size);
void *dx_make_pipeline(void *ctx, const char *ps_hlsl, int position_offset, int position_components,
	int color_offset, int is_color_ubyte4n, int uv_offset, int primitive, int is_depth_write, int depth_compare);
void dx_discard_pipeline(void *pipeline);
void dx_draw_pipeline(void *ctx, void *image, void *pipeline, void *vertex_buf, int vertex_buf_size, int stride,
	void *index_buf, int index_buf_size, int base, int count, const float *constants, void *texture,
	const int *sampler, const int *rects);
void dx_draw(void *ctx, void *image, int width, int height, void *vertex_buf, int stride, int base, int count,
	const float *mvp, const float *tint, int topology, void *pipeline, const int *scissor);
int dx_dispatch(void *ctx, void *image, int w, int h, const char *cs_hlsl);

#endif
