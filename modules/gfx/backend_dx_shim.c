// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Flat C functions for the Direct3D 12 backend `backend_dx.w`, over vkd3d.
// TODO: D3D12 COM interfaces and structs + unions are not expressible in W FFI

// NOTE: tcc can't parse the vkd3d headers so we just fail with a fix hint instead of users ending up with a header syntax error
#if defined(__TINYC__)
#error "gfx: the dx backend needs a C compiler != tcc for vkd3d headers, build with `-cc cc` (gcc or clang)"
#endif

#define COBJMACROS
#define WIDL_C_INLINE_WRAPPERS
#define INITGUID
#include <vkd3d/vkd3d_windows.h>
#include <vkd3d/vkd3d_d3d12.h>
#include <vkd3d/vkd3d_utils.h>
#include <vkd3d/vkd3d_d3dcompiler.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>

#define DX_ALIGN(v, a) (((v) + ((a) - 1)) & ~((a) - 1))
#define DX_SAMPLE_COUNTS 5 // 1, 2, 4, 8 and 16 samples per pixel
#define DX_DEPTH_FORMAT DXGI_FORMAT_D32_FLOAT
#define DX_VIEW_HEAP_UAV_SLOT 0
#define DX_VIEW_HEAP_SRV_SLOT 1

typedef struct {
	ID3D12Resource *color; // COMMON between submissions
	ID3D12Resource *msaa_color; // RENDER_TARGET between submissions, NULL without MSAA
	ID3D12Resource *depth; // DEPTH_WRITE always, `sample_count` samples
	int width;
	int height;
	int sample_count;
} DxImage;

typedef struct {
	char *hlsl;
	D3D12_INPUT_ELEMENT_DESC input_elements[3];
	int input_element_count;
	D3D12_PRIMITIVE_TOPOLOGY_TYPE topology_type;
	D3D12_PRIMITIVE_TOPOLOGY topology;
	BOOL is_depth_enabled;
	BOOL is_depth_write;
	D3D12_COMPARISON_FUNC depth_compare;
	BOOL is_depth_bound; // draws bind the target depth buffer, the PSO declares DX_DEPTH_FORMAT
	ID3D12PipelineState *pso[DX_SAMPLE_COUNTS];
} DxPipeline;

typedef struct {
	ID3D12Device *device;
	ID3D12CommandQueue *queue;
	ID3D12CommandAllocator *command_allocator;
	ID3D12GraphicsCommandList *command_list;
	ID3D12Fence *fence;
	HANDLE fence_event;
	UINT64 fence_value;
	ID3D12DescriptorHeap *rtv_heap;
	ID3D12DescriptorHeap *dsv_heap;
	ID3D12DescriptorHeap *view_heap; // shader-visible CBV_SRV_UAV heap
	ID3D12DescriptorHeap *sampler_heap; // shader-visible sampler heap with 1 sampler
	UINT view_increment;
	ID3D12RootSignature *root_sig;
	ID3D12RootSignature *compute_root_sig;
	DxPipeline *primitive_pipelines[3]; // pos3 + col4 pipelines of `dx_draw`, 0 points, 1 lines, 2 triangles
	DxImage *white_image; // 1x1, sampled by draws without a texture
} DxCtx;

static const char *dx_hlsl_prefix =
	"cbuffer PC : register(b0) { float4x4 mvp; float4 tint; };\n"
	"Texture2D tex : register(t0);\n"
	"SamplerState smp : register(s0);\n"
	"struct VSOut { float4 pos : SV_POSITION; float4 col : COLOR; float2 uv : TEXCOORD0; };\n";

static const char *dx_hlsl_builtin_ps =
	"float4 ps_main(VSOut i) : SV_TARGET { return i.col * tint * tex.Sample(smp, i.uv); }\n";

static int dx_sample_index(int sample_count) {
	for (int i = 0; i < DX_SAMPLE_COUNTS; i++)
		if (sample_count == (1 << i))
			return i;
	return -1;
}

// dx_wait submits the closed command list and blocks until the GPU is done.
static void dx_wait(DxCtx *c) {
	ID3D12CommandList *lists[1];
	lists[0] = (ID3D12CommandList *)c->command_list;
	ID3D12CommandQueue_ExecuteCommandLists(c->queue, 1, lists);
	c->fence_value++;
	ID3D12CommandQueue_Signal(c->queue, c->fence, c->fence_value);
	if (ID3D12Fence_GetCompletedValue(c->fence) < c->fence_value) {
		ID3D12Fence_SetEventOnCompletion(c->fence, c->fence_value, c->fence_event);
		vkd3d_wait_event(c->fence_event, ~0u);
	}
}

// dx_begin resets the allocator and command list for recording.
static void dx_begin(DxCtx *c) {
	ID3D12CommandAllocator_Reset(c->command_allocator);
	ID3D12GraphicsCommandList_Reset(c->command_list, c->command_allocator, NULL);
}

// dx_barrier adds a transition barrier of `res` from `before` to `after` to the command list.
static void dx_barrier(DxCtx *c, ID3D12Resource *res, D3D12_RESOURCE_STATES before, D3D12_RESOURCE_STATES after) {
	D3D12_RESOURCE_BARRIER barrier;
	memset(&barrier, 0, sizeof(barrier));
	barrier.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
	barrier.Flags = D3D12_RESOURCE_BARRIER_FLAG_NONE;
	barrier.Transition.pResource = res;
	barrier.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
	barrier.Transition.StateBefore = before;
	barrier.Transition.StateAfter = after;
	ID3D12GraphicsCommandList_ResourceBarrier(c->command_list, 1, &barrier);
}

// dx_view_handles returns the CPU and GPU handles of descriptor `slot` of `view_heap`.
static void dx_view_handles(DxCtx *c, UINT slot, D3D12_CPU_DESCRIPTOR_HANDLE *cpu, D3D12_GPU_DESCRIPTOR_HANDLE *gpu) {
	*cpu = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(c->view_heap);
	*gpu = ID3D12DescriptorHeap_GetGPUDescriptorHandleForHeapStart(c->view_heap);
	cpu->ptr += (SIZE_T)slot * c->view_increment;
	gpu->ptr += (UINT64)slot * c->view_increment;
}

// dx_make_root_sig serializes `root_signature_desc` into a root signature at `out`.
static int dx_make_root_sig(DxCtx *c, const D3D12_ROOT_SIGNATURE_DESC *root_signature_desc, ID3D12RootSignature **out) {
	ID3DBlob *serialized = NULL, *error_blob = NULL;
	if (D3D12SerializeRootSignature(root_signature_desc, D3D_ROOT_SIGNATURE_VERSION_1, &serialized, &error_blob) < 0) {
		if (error_blob) {
			fprintf(stderr, "gfx dx: root signature: %.*s\n", (int)ID3D10Blob_GetBufferSize(error_blob),
				(char *)ID3D10Blob_GetBufferPointer(error_blob));
			ID3D10Blob_Release(error_blob);
		}
		return 0;
	}
	int ok = ID3D12Device_CreateRootSignature(c->device, 0, ID3D10Blob_GetBufferPointer(serialized),
		ID3D10Blob_GetBufferSize(serialized), &IID_ID3D12RootSignature, (void **)out) >= 0;
	ID3D10Blob_Release(serialized);
	return ok;
}

// dx_setup_root_sigs builds the graphics root signature with the mvp + tint root constants (b0),
// a texture (t0) and a sampler (s0), and the compute one with an UAV (u0) and the image size (b0).
static int dx_setup_root_sigs(DxCtx *c) {
	D3D12_DESCRIPTOR_RANGE ranges[3];
	memset(ranges, 0, sizeof(ranges));
	ranges[0].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SRV;
	ranges[0].NumDescriptors = 1;
	ranges[1].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_SAMPLER;
	ranges[1].NumDescriptors = 1;
	ranges[2].RangeType = D3D12_DESCRIPTOR_RANGE_TYPE_UAV;
	ranges[2].NumDescriptors = 1;
	D3D12_ROOT_PARAMETER graphics_params[3];
	memset(graphics_params, 0, sizeof(graphics_params));
	graphics_params[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS;
	graphics_params[0].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
	graphics_params[0].Constants.Num32BitValues = 20;
	graphics_params[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
	graphics_params[1].ShaderVisibility = D3D12_SHADER_VISIBILITY_PIXEL;
	graphics_params[1].DescriptorTable.NumDescriptorRanges = 1;
	graphics_params[1].DescriptorTable.pDescriptorRanges = &ranges[0];
	graphics_params[2].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
	graphics_params[2].ShaderVisibility = D3D12_SHADER_VISIBILITY_PIXEL;
	graphics_params[2].DescriptorTable.NumDescriptorRanges = 1;
	graphics_params[2].DescriptorTable.pDescriptorRanges = &ranges[1];
	D3D12_ROOT_SIGNATURE_DESC root_signature_desc;
	memset(&root_signature_desc, 0, sizeof(root_signature_desc));
	root_signature_desc.NumParameters = 3;
	root_signature_desc.pParameters = graphics_params;
	root_signature_desc.Flags = D3D12_ROOT_SIGNATURE_FLAG_ALLOW_INPUT_ASSEMBLER_INPUT_LAYOUT;
	if (!dx_make_root_sig(c, &root_signature_desc, &c->root_sig))
		return 0;
	D3D12_ROOT_PARAMETER compute_params[2];
	memset(compute_params, 0, sizeof(compute_params));
	compute_params[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE;
	compute_params[0].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
	compute_params[0].DescriptorTable.NumDescriptorRanges = 1;
	compute_params[0].DescriptorTable.pDescriptorRanges = &ranges[2];
	compute_params[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS;
	compute_params[1].ShaderVisibility = D3D12_SHADER_VISIBILITY_ALL;
	compute_params[1].Constants.Num32BitValues = 2;
	memset(&root_signature_desc, 0, sizeof(root_signature_desc));
	root_signature_desc.NumParameters = 2;
	root_signature_desc.pParameters = compute_params;
	return dx_make_root_sig(c, &root_signature_desc, &c->compute_root_sig);
}

// dx_compile compiles entry point `entry` of `hlsl` for `target`, printing errors.
static ID3DBlob *dx_compile(const char *hlsl, const char *entry, const char *target) {
	ID3DBlob *code = NULL, *error_blob = NULL;
	if (D3DCompile(hlsl, strlen(hlsl), NULL, NULL, NULL, entry, target, 0, 0, &code, &error_blob) < 0) {
		if (error_blob) {
			fprintf(stderr, "gfx dx: HLSL %s failed:\n%s\n%.*s\n", entry, hlsl, (int)ID3D10Blob_GetBufferSize(error_blob),
				(char *)ID3D10Blob_GetBufferPointer(error_blob));
			ID3D10Blob_Release(error_blob);
		}
		return NULL;
	}
	return code;
}

// dx_build_pso compiles the module of `p` and returns its PSO for `sample_count` samples, or NULL.
static ID3D12PipelineState *dx_build_pso(DxCtx *c, const DxPipeline *pipeline, int sample_count) {
	ID3DBlob *vertex_blob = dx_compile(pipeline->hlsl, "vs_main", "vs_5_0");
	if (!vertex_blob)
		return NULL;
	ID3DBlob *pixel_blob = dx_compile(pipeline->hlsl, "ps_main", "ps_5_0");
	if (!pixel_blob) {
		ID3D10Blob_Release(vertex_blob);
		return NULL;
	}
	D3D12_GRAPHICS_PIPELINE_STATE_DESC pso_desc;
	memset(&pso_desc, 0, sizeof(pso_desc));
	pso_desc.pRootSignature = c->root_sig;
	pso_desc.VS.pShaderBytecode = ID3D10Blob_GetBufferPointer(vertex_blob);
	pso_desc.VS.BytecodeLength = ID3D10Blob_GetBufferSize(vertex_blob);
	pso_desc.PS.pShaderBytecode = ID3D10Blob_GetBufferPointer(pixel_blob);
	pso_desc.PS.BytecodeLength = ID3D10Blob_GetBufferSize(pixel_blob);
	pso_desc.InputLayout.pInputElementDescs = pipeline->input_elements;
	pso_desc.InputLayout.NumElements = pipeline->input_element_count;
	pso_desc.PrimitiveTopologyType = pipeline->topology_type;
	pso_desc.NumRenderTargets = 1;
	pso_desc.RTVFormats[0] = DXGI_FORMAT_R8G8B8A8_UNORM;
	pso_desc.SampleDesc.Count = sample_count;
	pso_desc.SampleMask = 0xffffffff;
	pso_desc.RasterizerState.FillMode = D3D12_FILL_MODE_SOLID;
	pso_desc.RasterizerState.CullMode = D3D12_CULL_MODE_NONE;
	pso_desc.RasterizerState.DepthClipEnable = TRUE;
	if (pipeline->is_depth_bound) {
		pso_desc.DSVFormat = DX_DEPTH_FORMAT;
		pso_desc.DepthStencilState.DepthEnable = pipeline->is_depth_enabled;
		pso_desc.DepthStencilState.DepthWriteMask = pipeline->is_depth_write ? D3D12_DEPTH_WRITE_MASK_ALL : D3D12_DEPTH_WRITE_MASK_ZERO;
		pso_desc.DepthStencilState.DepthFunc = pipeline->depth_compare;
	}
	pso_desc.BlendState.RenderTarget[0].BlendEnable = TRUE;
	pso_desc.BlendState.RenderTarget[0].SrcBlend = D3D12_BLEND_SRC_ALPHA;
	pso_desc.BlendState.RenderTarget[0].DestBlend = D3D12_BLEND_INV_SRC_ALPHA;
	pso_desc.BlendState.RenderTarget[0].BlendOp = D3D12_BLEND_OP_ADD;
	pso_desc.BlendState.RenderTarget[0].SrcBlendAlpha = D3D12_BLEND_ONE;
	pso_desc.BlendState.RenderTarget[0].DestBlendAlpha = D3D12_BLEND_INV_SRC_ALPHA;
	pso_desc.BlendState.RenderTarget[0].BlendOpAlpha = D3D12_BLEND_OP_ADD;
	pso_desc.BlendState.RenderTarget[0].RenderTargetWriteMask = D3D12_COLOR_WRITE_ENABLE_ALL;
	ID3D12PipelineState *pso = NULL;
	if (ID3D12Device_CreateGraphicsPipelineState(c->device, &pso_desc, &IID_ID3D12PipelineState, (void **)&pso) < 0)
		pso = NULL;
	ID3D10Blob_Release(vertex_blob);
	ID3D10Blob_Release(pixel_blob);
	return pso;
}

// dx_pipeline_pso returns the PSO of `p` for `sample_count` samples, built on first use.
static ID3D12PipelineState *dx_pipeline_pso(DxCtx *c, DxPipeline *pipeline, int sample_count) {
	int sample_index = dx_sample_index(sample_count);
	if (sample_index < 0)
		return NULL;
	if (!pipeline->pso[sample_index])
		pipeline->pso[sample_index] = dx_build_pso(c, pipeline, sample_count);
	return pipeline->pso[sample_index];
}

// dx_vertex_element sets `e` to attribute `semantic` of `format` at byte `offset`.
static void dx_vertex_element(D3D12_INPUT_ELEMENT_DESC *e, const char *semantic, DXGI_FORMAT format, int offset) {
	memset(e, 0, sizeof(*e));
	e->SemanticName = semantic;
	e->Format = format;
	e->AlignedByteOffset = offset;
	e->InputSlotClass = D3D12_INPUT_CLASSIFICATION_PER_VERTEX_DATA;
}

// dx_new_pipeline returns a pipeline of a vertex layout without color or uv at offset -1 and HLSL `ps_hlsl`,
// NULL for the built-in fragment. `primitive` is 0 points, 1 lines or 2 triangles. Returns NULL on errors.
static DxPipeline *dx_new_pipeline(DxCtx *c, const char *ps_hlsl, int position_offset, int position_components,
	int color_offset, int is_color_ubyte4n, int uv_offset, int primitive, int is_depth_write, int depth_compare,
	BOOL is_depth_bound) {
	// indexed by gfx `CompareFunc`: always, never, less, less_equal, greater, greater_equal, equal, not_equal
	static const D3D12_COMPARISON_FUNC compare_funcs[8] = {D3D12_COMPARISON_FUNC_ALWAYS,
		D3D12_COMPARISON_FUNC_NEVER, D3D12_COMPARISON_FUNC_LESS, D3D12_COMPARISON_FUNC_LESS_EQUAL,
		D3D12_COMPARISON_FUNC_GREATER, D3D12_COMPARISON_FUNC_GREATER_EQUAL, D3D12_COMPARISON_FUNC_EQUAL,
		D3D12_COMPARISON_FUNC_NOT_EQUAL};
	static const DXGI_FORMAT position_formats[5] = {DXGI_FORMAT_UNKNOWN, DXGI_FORMAT_R32_FLOAT,
		DXGI_FORMAT_R32G32_FLOAT, DXGI_FORMAT_R32G32B32_FLOAT, DXGI_FORMAT_R32G32B32A32_FLOAT};
	static const char *position_exprs[5] = {"", "", "float4(pos, 0.0, 1.0)", "float4(pos, 1.0)", "pos"};
	if (position_components < 2 || position_components > 4 || depth_compare < 0 || depth_compare > 7)
		return NULL;
	DxPipeline *pipeline = calloc(1, sizeof(DxPipeline));
	dx_vertex_element(&pipeline->input_elements[pipeline->input_element_count++], "POSITION", position_formats[position_components], position_offset);
	if (color_offset >= 0)
		dx_vertex_element(&pipeline->input_elements[pipeline->input_element_count++], "COLOR",
			is_color_ubyte4n ? DXGI_FORMAT_R8G8B8A8_UNORM : DXGI_FORMAT_R32G32B32A32_FLOAT, color_offset);
	if (uv_offset >= 0)
		dx_vertex_element(&pipeline->input_elements[pipeline->input_element_count++], "TEXCOORD", DXGI_FORMAT_R32G32_FLOAT, uv_offset);
	// the vertex stage declares exactly the attributes the layout has, others get defaults
	char vertex_hlsl[512];
	snprintf(vertex_hlsl, sizeof(vertex_hlsl),
		"VSOut vs_main(float%d pos : POSITION%s%s) {\n"
		"\tVSOut o;\n\to.pos = mul(mvp, %s);\n\to.col = %s;\n\to.uv = %s;\n\treturn o;\n}\n",
		position_components, color_offset >= 0 ? ", float4 col : COLOR" : "",
		uv_offset >= 0 ? ", float2 uv : TEXCOORD0" : "", position_exprs[position_components],
		color_offset >= 0 ? "col" : "float4(1.0, 1.0, 1.0, 1.0)", uv_offset >= 0 ? "uv" : "float2(0.0, 0.0)");
	const char *pixel_hlsl = ps_hlsl ? ps_hlsl : dx_hlsl_builtin_ps;
	size_t hlsl_size = strlen(dx_hlsl_prefix) + strlen(vertex_hlsl) + strlen(pixel_hlsl) + 1;
	pipeline->hlsl = malloc(hlsl_size);
	snprintf(pipeline->hlsl, hlsl_size, "%s%s%s", dx_hlsl_prefix, vertex_hlsl, pixel_hlsl);
	if (primitive == 0) {
		pipeline->topology_type = D3D12_PRIMITIVE_TOPOLOGY_TYPE_POINT;
		pipeline->topology = D3D_PRIMITIVE_TOPOLOGY_POINTLIST;
	} else if (primitive == 1) {
		pipeline->topology_type = D3D12_PRIMITIVE_TOPOLOGY_TYPE_LINE;
		pipeline->topology = D3D_PRIMITIVE_TOPOLOGY_LINELIST;
	} else {
		pipeline->topology_type = D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE;
		pipeline->topology = D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST;
	}
	pipeline->is_depth_bound = is_depth_bound;
	pipeline->is_depth_write = is_depth_write != 0;
	pipeline->depth_compare = compare_funcs[depth_compare];
	pipeline->is_depth_enabled = pipeline->is_depth_write || depth_compare != 0;
	// a module that does not compile fails here rather than on every draw
	ID3D12PipelineState *pso = dx_pipeline_pso(c, pipeline, 1);
	if (!pso) {
		free(pipeline->hlsl);
		free(pipeline);
		return NULL;
	}
	return pipeline;
}

// dx_make_pipeline returns a pipeline of `dx_new_pipeline` whose draws bind the target depth buffer.
void *dx_make_pipeline(void *ctx, const char *ps_hlsl, int position_offset, int position_components,
	int color_offset, int is_color_ubyte4n, int uv_offset, int primitive, int is_depth_write, int depth_compare) {
	return dx_new_pipeline(ctx, ps_hlsl, position_offset, position_components, color_offset, is_color_ubyte4n,
		uv_offset, primitive, is_depth_write, depth_compare, TRUE);
}

// dx_discard_pipeline releases a pipeline of `dx_make_pipeline` and its PSOs.
void dx_discard_pipeline(void *pipeline) {
	DxPipeline *p = pipeline;
	if (!p)
		return;
	for (int i = 0; i < DX_SAMPLE_COUNTS; i++)
		if (p->pso[i])
			ID3D12PipelineState_Release(p->pso[i]);
	free(p->hlsl);
	free(p);
}

// dx_make_resource creates a committed resource in a heap of `heap_type`, or returns NULL.
static ID3D12Resource *dx_make_resource(DxCtx *c, D3D12_HEAP_TYPE heap_type, const D3D12_RESOURCE_DESC *resource_desc,
	D3D12_RESOURCE_STATES state, const D3D12_CLEAR_VALUE *clear) {
	D3D12_HEAP_PROPERTIES heap_properties;
	memset(&heap_properties, 0, sizeof(heap_properties));
	heap_properties.Type = heap_type;
	ID3D12Resource *res = NULL;
	if (ID3D12Device_CreateCommittedResource(c->device, &heap_properties, D3D12_HEAP_FLAG_NONE, resource_desc, state, clear,
			&IID_ID3D12Resource, (void **)&res) < 0)
		return NULL;
	return res;
}

// dx_texture_desc fills a 2D texture description of `format` with `samples` per pixel.
static void dx_texture_desc(D3D12_RESOURCE_DESC *desc, int w, int h, DXGI_FORMAT format, int sample_count, D3D12_RESOURCE_FLAGS flags) {
	memset(desc, 0, sizeof(*desc));
	desc->Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
	desc->Width = w;
	desc->Height = h;
	desc->DepthOrArraySize = 1;
	desc->MipLevels = 1;
	desc->Format = format;
	desc->SampleDesc.Count = sample_count;
	desc->Layout = D3D12_TEXTURE_LAYOUT_UNKNOWN;
	desc->Flags = flags;
}

// dx_buffer_desc fills a buffer description of `size` bytes.
static void dx_buffer_desc(D3D12_RESOURCE_DESC *desc, UINT64 size) {
	memset(desc, 0, sizeof(*desc));
	desc->Dimension = D3D12_RESOURCE_DIMENSION_BUFFER;
	desc->Width = size;
	desc->Height = 1;
	desc->DepthOrArraySize = 1;
	desc->MipLevels = 1;
	desc->Format = DXGI_FORMAT_UNKNOWN;
	desc->SampleDesc.Count = 1;
	desc->Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
}

// dx_discard_image releases an image of `dx_make_image`.
void dx_discard_image(void *image) {
	DxImage *img = image;
	if (!img)
		return;
	if (img->color)
		ID3D12Resource_Release(img->color);
	if (img->msaa_color)
		ID3D12Resource_Release(img->msaa_color);
	if (img->depth)
		ID3D12Resource_Release(img->depth);
	free(img);
}

// dx_make_image creates an rgba8 image with a depth buffer, both with `sample_count` samples per pixel,
// or returns NULL.
void *dx_make_image(void *ctx, int w, int h, int sample_count) {
	DxCtx *c = ctx;
	if (dx_sample_index(sample_count) < 0)
		return NULL;
	DxImage *img = calloc(1, sizeof(DxImage));
	img->width = w;
	img->height = h;
	img->sample_count = sample_count;
	D3D12_RESOURCE_DESC resource_desc;
	dx_texture_desc(&resource_desc, w, h, DXGI_FORMAT_R8G8B8A8_UNORM, 1,
		D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET | D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS);
	img->color = dx_make_resource(c, D3D12_HEAP_TYPE_DEFAULT, &resource_desc, D3D12_RESOURCE_STATE_COMMON, NULL);
	if (sample_count > 1) {
		dx_texture_desc(&resource_desc, w, h, DXGI_FORMAT_R8G8B8A8_UNORM, sample_count, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET);
		img->msaa_color = dx_make_resource(c, D3D12_HEAP_TYPE_DEFAULT, &resource_desc, D3D12_RESOURCE_STATE_RENDER_TARGET, NULL);
	}
	D3D12_CLEAR_VALUE depth_clear;
	memset(&depth_clear, 0, sizeof(depth_clear));
	depth_clear.Format = DX_DEPTH_FORMAT;
	depth_clear.DepthStencil.Depth = 1.0f;
	dx_texture_desc(&resource_desc, w, h, DX_DEPTH_FORMAT, sample_count, D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL);
	img->depth = dx_make_resource(c, D3D12_HEAP_TYPE_DEFAULT, &resource_desc, D3D12_RESOURCE_STATE_DEPTH_WRITE, &depth_clear);
	if (!img->color || !img->depth || (sample_count > 1 && !img->msaa_color)) {
		dx_discard_image(img);
		return NULL;
	}
	return img;
}

// dx_draw_target returns the color texture draws into `img` render to.
static ID3D12Resource *dx_draw_target(DxImage *img) {
	return img->msaa_color ? img->msaa_color : img->color;
}

// dx_begin_target starts recording and makes the color of `img` the render target, with its depth
// buffer if `is_depth_bound`. It returns the render target view.
static D3D12_CPU_DESCRIPTOR_HANDLE dx_begin_target(DxCtx *c, DxImage *img, BOOL is_depth_bound) {
	D3D12_CPU_DESCRIPTOR_HANDLE rtv = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(c->rtv_heap);
	D3D12_CPU_DESCRIPTOR_HANDLE dsv = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(c->dsv_heap);
	dx_begin(c);
	ID3D12Device_CreateRenderTargetView(c->device, dx_draw_target(img), NULL, rtv);
	if (is_depth_bound)
		ID3D12Device_CreateDepthStencilView(c->device, img->depth, NULL, dsv);
	if (!img->msaa_color)
		dx_barrier(c, img->color, D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_RENDER_TARGET);
	ID3D12GraphicsCommandList_OMSetRenderTargets(c->command_list, 1, &rtv, FALSE, is_depth_bound ? &dsv : NULL);
	return rtv;
}

// dx_end_target finishes and submits the recording of `dx_begin_target`.
static void dx_end_target(DxCtx *c, DxImage *img) {
	if (!img->msaa_color)
		dx_barrier(c, img->color, D3D12_RESOURCE_STATE_RENDER_TARGET, D3D12_RESOURCE_STATE_COMMON);
	ID3D12GraphicsCommandList_Close(c->command_list);
	dx_wait(c);
}

// dx_clear clears the color of `img` and its depth buffer to 1.0.
void dx_clear(void *ctx, void *image, float r, float g, float b, float a) {
	DxCtx *c = ctx;
	DxImage *img = image;
	D3D12_CPU_DESCRIPTOR_HANDLE rtv = dx_begin_target(c, img, TRUE);
	D3D12_CPU_DESCRIPTOR_HANDLE dsv = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(c->dsv_heap);
	float color[4];
	color[0] = r;
	color[1] = g;
	color[2] = b;
	color[3] = a;
	ID3D12GraphicsCommandList_ClearRenderTargetView(c->command_list, rtv, color, 0, NULL);
	ID3D12GraphicsCommandList_ClearDepthStencilView(c->command_list, dsv, D3D12_CLEAR_FLAG_DEPTH, 1.0f, 0, 0, NULL);
	dx_end_target(c, img);
}

// dx_resolve resolves the multisampled color of `img` into its single-sample color, a no-op without MSAA.
void dx_resolve(void *ctx, void *image) {
	DxCtx *c = ctx;
	DxImage *img = image;
	if (!img->msaa_color)
		return;
	dx_begin(c);
	dx_barrier(c, img->msaa_color, D3D12_RESOURCE_STATE_RENDER_TARGET, D3D12_RESOURCE_STATE_RESOLVE_SOURCE);
	dx_barrier(c, img->color, D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_RESOLVE_DEST);
	ID3D12GraphicsCommandList_ResolveSubresource(c->command_list, img->color, 0, img->msaa_color, 0, DXGI_FORMAT_R8G8B8A8_UNORM);
	dx_barrier(c, img->color, D3D12_RESOURCE_STATE_RESOLVE_DEST, D3D12_RESOURCE_STATE_COMMON);
	dx_barrier(c, img->msaa_color, D3D12_RESOURCE_STATE_RESOLVE_SOURCE, D3D12_RESOURCE_STATE_RENDER_TARGET);
	ID3D12GraphicsCommandList_Close(c->command_list);
	dx_wait(c);
}

// dx_read_region copies region `x`,`y`,`w`,`h` of the color of `img` into tightly packed rgba8 `dst`,
// unpadding D3D12's 256-byte row pitch.
void dx_read_region(void *ctx, void *image, int x, int y, int w, int h, unsigned char *dst) {
	DxCtx *c = ctx;
	ID3D12Resource *tex = ((DxImage *)image)->color;
	UINT row_pitch = DX_ALIGN(w * 4, D3D12_TEXTURE_DATA_PITCH_ALIGNMENT);
	UINT64 size = (UINT64)row_pitch * h;
	D3D12_RESOURCE_DESC buffer_desc;
	dx_buffer_desc(&buffer_desc, size);
	ID3D12Resource *readback_buffer = dx_make_resource(c, D3D12_HEAP_TYPE_READBACK, &buffer_desc, D3D12_RESOURCE_STATE_COPY_DEST, NULL);
	if (!readback_buffer)
		return;
	D3D12_TEXTURE_COPY_LOCATION src_location, dst_location;
	memset(&src_location, 0, sizeof(src_location));
	src_location.pResource = tex;
	src_location.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
	src_location.SubresourceIndex = 0;
	memset(&dst_location, 0, sizeof(dst_location));
	dst_location.pResource = readback_buffer;
	dst_location.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
	dst_location.PlacedFootprint.Offset = 0;
	dst_location.PlacedFootprint.Footprint.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
	dst_location.PlacedFootprint.Footprint.Width = w;
	dst_location.PlacedFootprint.Footprint.Height = h;
	dst_location.PlacedFootprint.Footprint.Depth = 1;
	dst_location.PlacedFootprint.Footprint.RowPitch = row_pitch;
	D3D12_BOX box;
	box.left = x;
	box.top = y;
	box.front = 0;
	box.right = x + w;
	box.bottom = y + h;
	box.back = 1;
	dx_begin(c);
	dx_barrier(c, tex, D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_COPY_SOURCE);
	ID3D12GraphicsCommandList_CopyTextureRegion(c->command_list, &dst_location, 0, 0, 0, &src_location, &box);
	dx_barrier(c, tex, D3D12_RESOURCE_STATE_COPY_SOURCE, D3D12_RESOURCE_STATE_COMMON);
	ID3D12GraphicsCommandList_Close(c->command_list);
	dx_wait(c);
	void *mapped = NULL;
	D3D12_RANGE range;
	range.Begin = 0;
	range.End = size;
	ID3D12Resource_Map(readback_buffer, 0, &range, &mapped);
	unsigned char *base = mapped;
	for (int row = 0; row < h; row++)
		memcpy(dst + (size_t)row * w * 4, base + (size_t)row * row_pitch, (size_t)w * 4);
	ID3D12Resource_Unmap(readback_buffer, 0, NULL);
	ID3D12Resource_Release(readback_buffer);
}

// dx_update_image uploads tightly packed rgba8 `src` into the color of `img`.
void dx_update_image(void *ctx, void *image, int w, int h, const unsigned char *src) {
	DxCtx *c = ctx;
	ID3D12Resource *tex = ((DxImage *)image)->color;
	UINT row_pitch = DX_ALIGN(w * 4, D3D12_TEXTURE_DATA_PITCH_ALIGNMENT);
	UINT64 size = (UINT64)row_pitch * h;
	D3D12_RESOURCE_DESC buffer_desc;
	dx_buffer_desc(&buffer_desc, size);
	ID3D12Resource *upload_buffer = dx_make_resource(c, D3D12_HEAP_TYPE_UPLOAD, &buffer_desc, D3D12_RESOURCE_STATE_GENERIC_READ, NULL);
	if (!upload_buffer)
		return;
	void *mapped = NULL;
	D3D12_RANGE empty_range;
	empty_range.Begin = 0;
	empty_range.End = 0;
	ID3D12Resource_Map(upload_buffer, 0, &empty_range, &mapped);
	unsigned char *base = mapped;
	for (int row = 0; row < h; row++)
		memcpy(base + (size_t)row * row_pitch, src + (size_t)row * w * 4, (size_t)w * 4);
	ID3D12Resource_Unmap(upload_buffer, 0, NULL);
	D3D12_TEXTURE_COPY_LOCATION src_location, dst_location;
	memset(&src_location, 0, sizeof(src_location));
	src_location.pResource = upload_buffer;
	src_location.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
	src_location.PlacedFootprint.Offset = 0;
	src_location.PlacedFootprint.Footprint.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
	src_location.PlacedFootprint.Footprint.Width = w;
	src_location.PlacedFootprint.Footprint.Height = h;
	src_location.PlacedFootprint.Footprint.Depth = 1;
	src_location.PlacedFootprint.Footprint.RowPitch = row_pitch;
	memset(&dst_location, 0, sizeof(dst_location));
	dst_location.pResource = tex;
	dst_location.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
	dst_location.SubresourceIndex = 0;
	dx_begin(c);
	dx_barrier(c, tex, D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_COPY_DEST);
	ID3D12GraphicsCommandList_CopyTextureRegion(c->command_list, &dst_location, 0, 0, 0, &src_location, NULL);
	dx_barrier(c, tex, D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_COMMON);
	ID3D12GraphicsCommandList_Close(c->command_list);
	dx_wait(c);
	ID3D12Resource_Release(upload_buffer);
}

// dx_make_buffer creates an UPLOAD-heap buffer of `size` bytes, filled from `data` if given.
void *dx_make_buffer(void *ctx, int size, const unsigned char *data) {
	DxCtx *c = ctx;
	D3D12_RESOURCE_DESC buffer_desc;
	dx_buffer_desc(&buffer_desc, size);
	ID3D12Resource *res = dx_make_resource(c, D3D12_HEAP_TYPE_UPLOAD, &buffer_desc, D3D12_RESOURCE_STATE_GENERIC_READ, NULL);
	if (res && data) {
		void *mapped = NULL;
		D3D12_RANGE empty_range;
		empty_range.Begin = 0;
		empty_range.End = 0;
		ID3D12Resource_Map(res, 0, &empty_range, &mapped);
		memcpy(mapped, data, size);
		ID3D12Resource_Unmap(res, 0, NULL);
	}
	return res;
}

// dx_discard_buffer releases a buffer of `dx_make_buffer`.
void dx_discard_buffer(void *buf) {
	if (buf)
		ID3D12Resource_Release((ID3D12Resource *)buf);
}

// dx_update_buffer overwrites the first `size` bytes of `buf`.
void dx_update_buffer(void *bufv, const unsigned char *data, int size) {
	ID3D12Resource *buf = bufv;
	void *mapped = NULL;
	D3D12_RANGE empty_range;
	empty_range.Begin = 0;
	empty_range.End = 0;
	ID3D12Resource_Map(buf, 0, &empty_range, &mapped);
	memcpy(mapped, data, size);
	ID3D12Resource_Unmap(buf, 0, NULL);
}

// DxDraw is one draw call of `dx_submit_draw`. A zero `index_buffer` draws without indices.
typedef struct {
	DxImage *target;
	DxPipeline *pipeline;
	ID3D12Resource *vertex_buffer;
	UINT vertex_buffer_size;
	UINT stride;
	ID3D12Resource *index_buffer;
	UINT index_buffer_size;
	int base;
	int count;
	const float *constants; // mvp (16 floats) and tint (4 floats)
	DxImage *texture;
	D3D12_SAMPLER_DESC sampler;
	D3D12_VIEWPORT viewport;
	D3D12_RECT scissor;
} DxDraw;

// dx_submit_draw submits draw `draw`, a no-op if its pipeline has no PSO for the target.
static void dx_submit_draw(DxCtx *c, const DxDraw *draw) {
	ID3D12PipelineState *pso = dx_pipeline_pso(c, draw->pipeline, draw->target->sample_count);
	if (!pso)
		return;
	D3D12_CPU_DESCRIPTOR_HANDLE srv_cpu, sampler_cpu;
	D3D12_GPU_DESCRIPTOR_HANDLE srv_gpu, sampler_gpu;
	dx_view_handles(c, DX_VIEW_HEAP_SRV_SLOT, &srv_cpu, &srv_gpu);
	ID3D12Device_CreateShaderResourceView(c->device, draw->texture->color, NULL, srv_cpu);
	sampler_cpu = ID3D12DescriptorHeap_GetCPUDescriptorHandleForHeapStart(c->sampler_heap);
	sampler_gpu = ID3D12DescriptorHeap_GetGPUDescriptorHandleForHeapStart(c->sampler_heap);
	ID3D12Device_CreateSampler(c->device, &draw->sampler, sampler_cpu);
	dx_begin_target(c, draw->target, draw->pipeline->is_depth_bound);
	dx_barrier(c, draw->texture->color, D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE);
	ID3D12DescriptorHeap *heaps[2];
	heaps[0] = c->view_heap;
	heaps[1] = c->sampler_heap;
	ID3D12GraphicsCommandList_SetDescriptorHeaps(c->command_list, 2, heaps);
	ID3D12GraphicsCommandList_RSSetViewports(c->command_list, 1, &draw->viewport);
	ID3D12GraphicsCommandList_RSSetScissorRects(c->command_list, 1, &draw->scissor);
	ID3D12GraphicsCommandList_SetGraphicsRootSignature(c->command_list, c->root_sig);
	ID3D12GraphicsCommandList_SetPipelineState(c->command_list, pso);
	ID3D12GraphicsCommandList_SetGraphicsRoot32BitConstants(c->command_list, 0, 20, draw->constants, 0);
	ID3D12GraphicsCommandList_SetGraphicsRootDescriptorTable(c->command_list, 1, srv_gpu);
	ID3D12GraphicsCommandList_SetGraphicsRootDescriptorTable(c->command_list, 2, sampler_gpu);
	ID3D12GraphicsCommandList_IASetPrimitiveTopology(c->command_list, draw->pipeline->topology);
	D3D12_VERTEX_BUFFER_VIEW vbv;
	vbv.BufferLocation = ID3D12Resource_GetGPUVirtualAddress(draw->vertex_buffer);
	vbv.SizeInBytes = draw->vertex_buffer_size;
	vbv.StrideInBytes = draw->stride;
	ID3D12GraphicsCommandList_IASetVertexBuffers(c->command_list, 0, 1, &vbv);
	if (draw->index_buffer) {
		D3D12_INDEX_BUFFER_VIEW ibv;
		ibv.BufferLocation = ID3D12Resource_GetGPUVirtualAddress(draw->index_buffer);
		ibv.SizeInBytes = draw->index_buffer_size;
		ibv.Format = DXGI_FORMAT_R16_UINT;
		ID3D12GraphicsCommandList_IASetIndexBuffer(c->command_list, &ibv);
		ID3D12GraphicsCommandList_DrawIndexedInstanced(c->command_list, draw->count, 1, draw->base, 0, 0);
	} else {
		ID3D12GraphicsCommandList_DrawInstanced(c->command_list, draw->count, 1, draw->base, 0);
	}
	dx_barrier(c, draw->texture->color, D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_COMMON);
	dx_end_target(c, draw->target);
}

// dx_sampler_desc fills `s` from gfx filters (0 nearest, 1 linear) and wraps (0 repeat, 1 clamp, 2 mirrored).
static void dx_sampler_desc(D3D12_SAMPLER_DESC *desc, int min_filter, int mag_filter, int wrap_u, int wrap_v) {
	static const D3D12_TEXTURE_ADDRESS_MODE address_modes[3] = {D3D12_TEXTURE_ADDRESS_MODE_WRAP,
		D3D12_TEXTURE_ADDRESS_MODE_CLAMP, D3D12_TEXTURE_ADDRESS_MODE_MIRROR};
	memset(desc, 0, sizeof(*desc));
	desc->Filter = (D3D12_FILTER)(((min_filter != 0) << 4) | ((mag_filter != 0) << 2));
	desc->AddressU = address_modes[wrap_u >= 0 && wrap_u < 3 ? wrap_u : 0];
	desc->AddressV = address_modes[wrap_v >= 0 && wrap_v < 3 ? wrap_v : 0];
	desc->AddressW = desc->AddressV;
	desc->MaxAnisotropy = 1;
	desc->ComparisonFunc = D3D12_COMPARISON_FUNC_NEVER;
	desc->MaxLOD = D3D12_FLOAT32_MAX;
}

// dx_draw_pipeline draws `count` u16 indices of `index_buf`, or vertices without it, from `base` into `image`.
// `sampler` is min/mag filter and u/v wrap, `rects` are viewport and scissor as x, y, w, h each.
void dx_draw_pipeline(void *ctx, void *image, void *pipeline, void *vertex_buf, int vertex_buf_size, int stride,
	void *index_buf, int index_buf_size, int base, int count, const float *constants, void *texture,
	const int *sampler, const int *rects) {
	DxCtx *c = ctx;
	DxDraw draw;
	memset(&draw, 0, sizeof(draw));
	draw.target = image;
	draw.pipeline = pipeline;
	draw.vertex_buffer = vertex_buf;
	draw.vertex_buffer_size = vertex_buf_size;
	draw.stride = stride;
	draw.index_buffer = index_buf;
	draw.index_buffer_size = index_buf_size;
	draw.base = base;
	draw.count = count;
	draw.constants = constants;
	draw.texture = texture ? texture : c->white_image;
	dx_sampler_desc(&draw.sampler, sampler[0], sampler[1], sampler[2], sampler[3]);
	draw.viewport.TopLeftX = rects[0];
	draw.viewport.TopLeftY = rects[1];
	draw.viewport.Width = rects[2];
	draw.viewport.Height = rects[3];
	draw.viewport.MinDepth = 0;
	draw.viewport.MaxDepth = 1;
	draw.scissor.left = rects[4];
	draw.scissor.top = rects[5];
	draw.scissor.right = rects[4] + rects[6];
	draw.scissor.bottom = rects[5] + rects[7];
	dx_submit_draw(c, &draw);
}

// dx_draw draws `count` pos3 + col4 vertices of `stride` bytes from `vertex_buf` at `base` into the whole of `image`,
// with root constants `mvp` (16 floats) and `tint` (4 floats), as `topology` 0 points, 1 lines or 2 triangles.
// `pipeline` replaces the built-in pipeline of `topology` if not NULL. `scissor` is x, y, w, h.
void dx_draw(void *ctx, void *image, int width, int height, void *vertex_buf, int stride, int base, int count,
	const float *mvp, const float *tint, int topology, void *pipeline, const int *scissor) {
	DxCtx *c = ctx;
	if (topology < 0 || topology > 2)
		return;
	float constants[20];
	memcpy(constants, mvp, 16 * sizeof(float));
	memcpy(constants + 16, tint, 4 * sizeof(float));
	DxDraw draw;
	memset(&draw, 0, sizeof(draw));
	draw.target = image;
	draw.pipeline = pipeline ? (DxPipeline *)pipeline : c->primitive_pipelines[topology];
	draw.vertex_buffer = vertex_buf;
	draw.vertex_buffer_size = stride * (base + count);
	draw.stride = stride;
	draw.base = base;
	draw.count = count;
	draw.constants = constants;
	draw.texture = c->white_image;
	dx_sampler_desc(&draw.sampler, 0, 0, 0, 0);
	draw.viewport.Width = width;
	draw.viewport.Height = height;
	draw.viewport.MaxDepth = 1;
	draw.scissor.left = scissor[0];
	draw.scissor.top = scissor[1];
	draw.scissor.right = scissor[0] + scissor[2];
	draw.scissor.bottom = scissor[1] + scissor[3];
	dx_submit_draw(c, &draw);
}

// dx_dispatch runs the compute shader `cs_hlsl` with one thread per pixel of the color of `img` as
// RWTexture2D UAV. It returns 0 if the shader does not compile or its pipeline can not be created.
int dx_dispatch(void *ctx, void *image, int w, int h, const char *cs_hlsl) {
	DxCtx *c = ctx;
	ID3D12Resource *tex = ((DxImage *)image)->color;
	ID3DBlob *compute_blob = dx_compile(cs_hlsl, "cs_main", "cs_5_0");
	if (!compute_blob)
		return 0;
	D3D12_COMPUTE_PIPELINE_STATE_DESC compute_pso_desc;
	memset(&compute_pso_desc, 0, sizeof(compute_pso_desc));
	compute_pso_desc.pRootSignature = c->compute_root_sig;
	compute_pso_desc.CS.pShaderBytecode = ID3D10Blob_GetBufferPointer(compute_blob);
	compute_pso_desc.CS.BytecodeLength = ID3D10Blob_GetBufferSize(compute_blob);
	ID3D12PipelineState *pso = NULL;
	int result = ID3D12Device_CreateComputePipelineState(c->device, &compute_pso_desc, &IID_ID3D12PipelineState, (void **)&pso);
	ID3D10Blob_Release(compute_blob);
	if (result < 0) {
		fprintf(stderr, "gfx dx: CreateComputePipelineState failed (0x%x)\n", result);
		return 0;
	}
	D3D12_UNORDERED_ACCESS_VIEW_DESC uav_desc;
	memset(&uav_desc, 0, sizeof(uav_desc));
	uav_desc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
	uav_desc.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2D;
	D3D12_CPU_DESCRIPTOR_HANDLE cpu;
	D3D12_GPU_DESCRIPTOR_HANDLE gpu;
	dx_view_handles(c, DX_VIEW_HEAP_UAV_SLOT, &cpu, &gpu);
	ID3D12Device_CreateUnorderedAccessView(c->device, tex, NULL, &uav_desc, cpu);
	dx_begin(c);
	ID3D12DescriptorHeap *heaps[1];
	heaps[0] = c->view_heap;
	ID3D12GraphicsCommandList_SetDescriptorHeaps(c->command_list, 1, heaps);
	dx_barrier(c, tex, D3D12_RESOURCE_STATE_COMMON, D3D12_RESOURCE_STATE_UNORDERED_ACCESS);
	ID3D12GraphicsCommandList_SetComputeRootSignature(c->command_list, c->compute_root_sig);
	ID3D12GraphicsCommandList_SetPipelineState(c->command_list, pso);
	ID3D12GraphicsCommandList_SetComputeRootDescriptorTable(c->command_list, 0, gpu);
	UINT image_size[2];
	image_size[0] = w;
	image_size[1] = h;
	ID3D12GraphicsCommandList_SetComputeRoot32BitConstants(c->command_list, 1, 2, image_size, 0);
	ID3D12GraphicsCommandList_Dispatch(c->command_list, w, h, 1);
	dx_barrier(c, tex, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COMMON);
	ID3D12GraphicsCommandList_Close(c->command_list);
	dx_wait(c);
	ID3D12PipelineState_Release(pso);
	return 1;
}

// dx_make_heap creates a descriptor heap of `type` with `count` descriptors at `out`.
static int dx_make_heap(DxCtx *c, D3D12_DESCRIPTOR_HEAP_TYPE type, UINT count, BOOL is_shader_visible,
	ID3D12DescriptorHeap **out) {
	D3D12_DESCRIPTOR_HEAP_DESC heap_desc;
	memset(&heap_desc, 0, sizeof(heap_desc));
	heap_desc.Type = type;
	heap_desc.NumDescriptors = count;
	heap_desc.Flags = is_shader_visible ? D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE : D3D12_DESCRIPTOR_HEAP_FLAG_NONE;
	return ID3D12Device_CreateDescriptorHeap(c->device, &heap_desc, &IID_ID3D12DescriptorHeap, (void **)out) >= 0;
}

void dx_shutdown(void *ctx);

// dx_setup creates the device, queue, command list, fence, descriptor heaps, root signatures, the
// primitive pipelines and the white texture, or returns NULL.
void *dx_setup(void) {
	DxCtx *c = calloc(1, sizeof(DxCtx));
	if (D3D12CreateDevice(NULL, D3D_FEATURE_LEVEL_11_0, &IID_ID3D12Device, (void **)&c->device) < 0) {
		free(c);
		return NULL;
	}
	D3D12_COMMAND_QUEUE_DESC queue_desc;
	memset(&queue_desc, 0, sizeof(queue_desc));
	queue_desc.Type = D3D12_COMMAND_LIST_TYPE_DIRECT;
	int ok = ID3D12Device_CreateCommandQueue(c->device, &queue_desc, &IID_ID3D12CommandQueue, (void **)&c->queue) >= 0
		&& ID3D12Device_CreateCommandAllocator(c->device, D3D12_COMMAND_LIST_TYPE_DIRECT, &IID_ID3D12CommandAllocator,
			(void **)&c->command_allocator) >= 0
		&& ID3D12Device_CreateCommandList(c->device, 0, D3D12_COMMAND_LIST_TYPE_DIRECT, c->command_allocator, NULL,
			&IID_ID3D12GraphicsCommandList, (void **)&c->command_list) >= 0
		&& ID3D12Device_CreateFence(c->device, 0, D3D12_FENCE_FLAG_NONE, &IID_ID3D12Fence, (void **)&c->fence) >= 0;
	if (ok) {
		ID3D12GraphicsCommandList_Close(c->command_list);
		c->fence_event = vkd3d_create_event();
		c->view_increment = ID3D12Device_GetDescriptorHandleIncrementSize(c->device, D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
		ok = dx_make_heap(c, D3D12_DESCRIPTOR_HEAP_TYPE_RTV, 1, FALSE, &c->rtv_heap)
			&& dx_make_heap(c, D3D12_DESCRIPTOR_HEAP_TYPE_DSV, 1, FALSE, &c->dsv_heap)
			&& dx_make_heap(c, D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, 2, TRUE, &c->view_heap)
			&& dx_make_heap(c, D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER, 1, TRUE, &c->sampler_heap)
			&& dx_setup_root_sigs(c);
	}
	for (int i = 0; ok && i < 3; i++) {
		c->primitive_pipelines[i] = dx_new_pipeline(c, NULL, 0, 3, 12, 0, -1, i, 0, 0, FALSE);
		ok = c->primitive_pipelines[i] != NULL;
	}
	if (ok) {
		c->white_image = dx_make_image(c, 1, 1, 1);
		ok = c->white_image != NULL;
	}
	if (!ok) {
		dx_shutdown(c);
		return NULL;
	}
	unsigned char white_pixel[4] = {255, 255, 255, 255};
	dx_update_image(c, c->white_image, 1, 1, white_pixel);
	return c;
}

// dx_shutdown releases everything `dx_setup` created.
void dx_shutdown(void *ctx) {
	DxCtx *c = ctx;
	if (!c)
		return;
	dx_discard_image(c->white_image);
	for (int i = 0; i < 3; i++)
		dx_discard_pipeline(c->primitive_pipelines[i]);
	if (c->compute_root_sig)
		ID3D12RootSignature_Release(c->compute_root_sig);
	if (c->root_sig)
		ID3D12RootSignature_Release(c->root_sig);
	if (c->sampler_heap)
		ID3D12DescriptorHeap_Release(c->sampler_heap);
	if (c->view_heap)
		ID3D12DescriptorHeap_Release(c->view_heap);
	if (c->dsv_heap)
		ID3D12DescriptorHeap_Release(c->dsv_heap);
	if (c->rtv_heap)
		ID3D12DescriptorHeap_Release(c->rtv_heap);
	if (c->fence_event)
		vkd3d_destroy_event(c->fence_event);
	if (c->fence)
		ID3D12Fence_Release(c->fence);
	if (c->command_list)
		ID3D12GraphicsCommandList_Release(c->command_list);
	if (c->command_allocator)
		ID3D12CommandAllocator_Release(c->command_allocator);
	if (c->queue)
		ID3D12CommandQueue_Release(c->queue);
	if (c->device)
		ID3D12Device_Release(c->device);
	free(c);
}
