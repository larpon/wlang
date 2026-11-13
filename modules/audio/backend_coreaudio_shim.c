// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Core Audio streams of the `audio` module. Each direction has one AUHAL output unit with interleaved `f32` at the
// client side of the unit. The shim enumerates devices with the HAL property API.

#include "backend_coreaudio_shim.h"

#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CA_ELEMENT_MAIN 0 // `kAudioObjectPropertyElementMain`, or `...Master` before macOS 12
#define CA_BUS_OUTPUT 0
#define CA_BUS_INPUT 1

typedef struct CaStream {
	AudioUnit unit;
	AudioDeviceID device;
	int is_capture;
	int is_default;
	int channels;
	int sample_rate;
	int is_started;
	UInt32 capture_frames_max;
	float *capture_data;
	ca_process_fn process;
	ca_notify_fn notify;
	void *user;
	pthread_mutex_t lock;
} CaStream;

static AudioObjectPropertyAddress ca_address(AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
	AudioObjectPropertyAddress address = {selector, scope, CA_ELEMENT_MAIN};
	return address;
}

static AudioObjectPropertyScope ca_scope(int is_capture) {
	return is_capture ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput;
}

static AudioDeviceID ca_default_device(int is_capture) {
	AudioObjectPropertyAddress address = ca_address(
		is_capture ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
		kAudioObjectPropertyScopeGlobal);
	AudioDeviceID device = kAudioObjectUnknown;
	UInt32 size = sizeof(device);
	if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, &device) != noErr) {
		return kAudioObjectUnknown;
	}
	return device;
}

// ca_channel_count returns channels of all streams of `device` in direction `is_capture`.
static int ca_channel_count(AudioDeviceID device, int is_capture) {
	AudioObjectPropertyAddress address = ca_address(kAudioDevicePropertyStreamConfiguration, ca_scope(is_capture));
	UInt32 size = 0;
	if (AudioObjectGetPropertyDataSize(device, &address, 0, NULL, &size) != noErr || size == 0) {
		return 0;
	}
	AudioBufferList *list = (AudioBufferList *)malloc(size);
	if (list == NULL) {
		return 0;
	}
	int channels = 0;
	if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, list) == noErr) {
		for (UInt32 i = 0; i < list->mNumberBuffers; i++) {
			channels += (int)list->mBuffers[i].mNumberChannels;
		}
	}
	free(list);
	return channels;
}

static int ca_nominal_rate(AudioDeviceID device) {
	AudioObjectPropertyAddress address = ca_address(kAudioDevicePropertyNominalSampleRate,
		kAudioObjectPropertyScopeGlobal);
	Float64 rate = 0;
	UInt32 size = sizeof(rate);
	if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &rate) != noErr) {
		return 0;
	}
	return (int)rate;
}

static void ca_device_name(AudioDeviceID device, char *out, int cap) {
	AudioObjectPropertyAddress address = ca_address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal);
	CFStringRef name = NULL;
	UInt32 size = sizeof(name);
	out[0] = 0;
	if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &name) != noErr || name == NULL) {
		snprintf(out, (size_t)cap, "Core Audio device %u", (unsigned)device);
		return;
	}
	if (!CFStringGetCString(name, out, cap, kCFStringEncodingUTF8)) {
		snprintf(out, (size_t)cap, "Core Audio device %u", (unsigned)device);
	}
	CFRelease(name);
}

// ca_devices returns an array of the devices with channels in direction `is_capture`. `malloc` allocates the array.
static AudioDeviceID *ca_devices(int is_capture, int *count) {
	*count = 0;
	AudioObjectPropertyAddress address = ca_address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal);
	UInt32 size = 0;
	if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &address, 0, NULL, &size) != noErr || size == 0) {
		return NULL;
	}
	AudioDeviceID *all = (AudioDeviceID *)malloc(size);
	if (all == NULL) {
		return NULL;
	}
	if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, all) != noErr) {
		free(all);
		return NULL;
	}
	int total = (int)(size / sizeof(AudioDeviceID));
	int kept = 0;
	for (int i = 0; i < total; i++) {
		if (ca_channel_count(all[i], is_capture) > 0) {
			all[kept++] = all[i];
		}
	}
	*count = kept;
	return all;
}

int32_t ca_device_count(int32_t is_capture) {
	int count = 0;
	free(ca_devices(is_capture, &count));
	return count;
}

int32_t ca_device_info(int32_t is_capture, int32_t index, struct CADeviceInfo *info) {
	int count = 0;
	AudioDeviceID *devices = ca_devices(is_capture, &count);
	if (index < 0 || index >= count) {
		free(devices);
		return 0;
	}
	AudioDeviceID device = devices[index];
	free(devices);
	memset(info, 0, sizeof(*info));
	info->id = device;
	info->is_default = device == ca_default_device(is_capture);
	info->channels = ca_channel_count(device, is_capture);
	info->sample_rate = ca_nominal_rate(device);
	info->sample_rate_min = info->sample_rate;
	info->sample_rate_max = info->sample_rate;
	AudioObjectPropertyAddress address = ca_address(kAudioDevicePropertyAvailableNominalSampleRates,
		kAudioObjectPropertyScopeGlobal);
	UInt32 size = 0;
	if (AudioObjectGetPropertyDataSize(device, &address, 0, NULL, &size) == noErr && size > 0) {
		AudioValueRange *ranges = (AudioValueRange *)malloc(size);
		if (ranges != NULL && AudioObjectGetPropertyData(device, &address, 0, NULL, &size, ranges) == noErr) {
			for (UInt32 i = 0; i < size / sizeof(AudioValueRange); i++) {
				if (i == 0 || (int)ranges[i].mMinimum < info->sample_rate_min) {
					info->sample_rate_min = (int)ranges[i].mMinimum;
				}
				if (i == 0 || (int)ranges[i].mMaximum > info->sample_rate_max) {
					info->sample_rate_max = (int)ranges[i].mMaximum;
				}
			}
		}
		free(ranges);
	}
	ca_device_name(device, info->name, (int)sizeof(info->name));
	return 1;
}

static OSStatus ca_on_render(void *ref, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, UInt32 bus,
	UInt32 frames, AudioBufferList *data) {
	CaStream *s = (CaStream *)ref;
	(void)time;
	(void)bus;
	if (data->mNumberBuffers == 1 && (int)data->mBuffers[0].mNumberChannels == s->channels) {
		s->process(s->user, data->mBuffers[0].mData, NULL, (int32_t)frames);
		return noErr;
	}
	// unit did not take the interleaved format, play silence instead of garbage
	for (UInt32 i = 0; i < data->mNumberBuffers; i++) {
		memset(data->mBuffers[i].mData, 0, data->mBuffers[i].mDataByteSize);
	}
	*flags |= kAudioUnitRenderAction_OutputIsSilence;
	return noErr;
}

static OSStatus ca_on_input(void *ref, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, UInt32 bus,
	UInt32 frames, AudioBufferList *unused) {
	CaStream *s = (CaStream *)ref;
	(void)unused;
	if (frames > s->capture_frames_max) {
		frames = s->capture_frames_max;
	}
	AudioBufferList list;
	list.mNumberBuffers = 1;
	list.mBuffers[0].mNumberChannels = (UInt32)s->channels;
	list.mBuffers[0].mDataByteSize = frames * (UInt32)s->channels * sizeof(float);
	list.mBuffers[0].mData = s->capture_data;
	OSStatus status = AudioUnitRender(s->unit, flags, time, bus, frames, &list);
	if (status == noErr) {
		s->process(s->user, NULL, s->capture_data, (int32_t)frames);
	}
	return status;
}

static OSStatus ca_set_device(CaStream *s, AudioDeviceID device) {
	return AudioUnitSetProperty(s->unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device,
		sizeof(device));
}

static OSStatus ca_set_format(CaStream *s) {
	AudioStreamBasicDescription format;
	memset(&format, 0, sizeof(format));
	format.mSampleRate = s->sample_rate;
	format.mFormatID = kAudioFormatLinearPCM;
	format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
	format.mBytesPerPacket = (UInt32)s->channels * sizeof(float);
	format.mFramesPerPacket = 1;
	format.mBytesPerFrame = format.mBytesPerPacket;
	format.mChannelsPerFrame = (UInt32)s->channels;
	format.mBitsPerChannel = 32;
	// client side of an AUHAL unit is the input scope of the output bus and the output scope of the input bus *bruh*
	if (s->is_capture) {
		return AudioUnitSetProperty(s->unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, CA_BUS_INPUT,
			&format, sizeof(format));
	}
	return AudioUnitSetProperty(s->unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, CA_BUS_OUTPUT,
		&format, sizeof(format));
}

// ca_set_buffer_frames sets requested IO buffer size of `device` to `frames` frames and returns the used frames.
static int ca_set_buffer_frames(AudioDeviceID device, int frames) {
	AudioObjectPropertyAddress address = ca_address(kAudioDevicePropertyBufferFrameSizeRange,
		kAudioObjectPropertyScopeGlobal);
	AudioValueRange range = {0, 0};
	UInt32 size = sizeof(range);
	if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &range) == noErr) {
		if (frames < (int)range.mMinimum) {
			frames = (int)range.mMinimum;
		}
		if (range.mMaximum > 0 && frames > (int)range.mMaximum) {
			frames = (int)range.mMaximum;
		}
	}
	address = ca_address(kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal);
	UInt32 buffer_frames = (UInt32)frames;
	AudioObjectSetPropertyData(device, &address, 0, NULL, sizeof(buffer_frames), &buffer_frames);
	size = sizeof(buffer_frames);
	if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &buffer_frames) != noErr) {
		return frames;
	}
	return (int)buffer_frames;
}

static OSStatus ca_on_default_changed(AudioObjectID object, UInt32 count, const AudioObjectPropertyAddress *addresses,
	void *ref) {
	CaStream *s = (CaStream *)ref;
	(void)object;
	(void)count;
	(void)addresses;
	AudioDeviceID device = ca_default_device(s->is_capture);
	if (device == kAudioObjectUnknown || device == s->device) {
		return noErr;
	}
	if (s->is_capture && ca_nominal_rate(device) != s->sample_rate) {
		pthread_mutex_lock(&s->lock);
		if (s->is_started) {
			AudioOutputUnitStop(s->unit);
		}
		pthread_mutex_unlock(&s->lock);
		s->notify(s->user, CA_EVENT_ERROR);
		return noErr;
	}
	pthread_mutex_lock(&s->lock);
	if (s->is_started) {
		AudioOutputUnitStop(s->unit);
	}
	AudioUnitUninitialize(s->unit);
	OSStatus status = ca_set_device(s, device);
	if (status == noErr) {
		status = ca_set_format(s);
	}
	if (status == noErr) {
		status = AudioUnitInitialize(s->unit);
	}
	if (status == noErr && s->is_started) {
		status = AudioOutputUnitStart(s->unit);
	}
	if (status == noErr) {
		s->device = device;
	}
	pthread_mutex_unlock(&s->lock);
	s->notify(s->user, status == noErr ? CA_EVENT_REROUTED : CA_EVENT_ERROR);
	return noErr;
}

static OSStatus ca_on_device_alive(AudioObjectID object, UInt32 count, const AudioObjectPropertyAddress *addresses,
	void *ref) {
	CaStream *s = (CaStream *)ref;
	(void)count;
	(void)addresses;
	UInt32 is_alive = 1;
	UInt32 size = sizeof(is_alive);
	AudioObjectPropertyAddress address = ca_address(kAudioDevicePropertyDeviceIsAlive,
		kAudioObjectPropertyScopeGlobal);
	if (AudioObjectGetPropertyData(object, &address, 0, NULL, &size, &is_alive) == noErr && !is_alive) {
		s->notify(s->user, CA_EVENT_ERROR);
	}
	return noErr;
}

static void ca_set_error(struct CAStreamInfo *info, const char *step, OSStatus status) {
	snprintf(info->error, sizeof(info->error), "%s failed (OSStatus %d)", step, (int)status);
}

static void ca_remove_listeners(CaStream *s) {
	AudioObjectPropertyAddress address;
	if (s->is_default) {
		address = ca_address(
			s->is_capture ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
			kAudioObjectPropertyScopeGlobal);
		AudioObjectRemovePropertyListener(kAudioObjectSystemObject, &address, ca_on_default_changed, s);
	} else {
		address = ca_address(kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal);
		AudioObjectRemovePropertyListener(s->device, &address, ca_on_device_alive, s);
	}
}

void ca_close(void *stream) {
	CaStream *s = (CaStream *)stream;
	if (s == NULL) {
		return;
	}
	ca_remove_listeners(s);
	if (s->unit != NULL) {
		AudioOutputUnitStop(s->unit);
		AudioUnitUninitialize(s->unit);
		AudioComponentInstanceDispose(s->unit);
	}
	pthread_mutex_destroy(&s->lock);
	free(s->capture_data);
	free(s);
}

void *ca_open(int32_t is_capture, uint32_t device_id, int32_t channels, int32_t sample_rate, int32_t period_frames,
	int32_t period_ms, int32_t periods, ca_process_fn process, ca_notify_fn notify, void *user,
	struct CAStreamInfo *info) {
	memset(info, 0, sizeof(*info));
	CaStream *s = (CaStream *)calloc(1, sizeof(CaStream));
	if (s == NULL) {
		snprintf(info->error, sizeof(info->error), "out of memory");
		return NULL;
	}
	pthread_mutex_init(&s->lock, NULL);
	s->is_capture = is_capture;
	s->process = process;
	s->notify = notify;
	s->user = user;
	s->is_default = device_id == 0;
	s->device = s->is_default ? ca_default_device(is_capture) : (AudioDeviceID)device_id;
	if (s->device == kAudioObjectUnknown) {
		snprintf(info->error, sizeof(info->error), "no default %s device", is_capture ? "capture" : "playback");
		ca_close(s);
		return NULL;
	}
	int device_channels = ca_channel_count(s->device, is_capture);
	if (device_channels < 1) {
		snprintf(info->error, sizeof(info->error), "device %u has no %s channels", (unsigned)s->device,
			is_capture ? "input" : "output");
		ca_close(s);
		return NULL;
	}
	int device_rate = ca_nominal_rate(s->device);
	s->channels = channels > 0 ? channels : device_channels;
	// output bus converts sample rates -> input bus delivers rate of device
	s->sample_rate = (!is_capture && sample_rate > 0) ? sample_rate : device_rate;
	if (s->sample_rate < 1) {
		s->sample_rate = 48000;
	}
	AudioComponentDescription description;
	memset(&description, 0, sizeof(description));
	description.componentType = kAudioUnitType_Output;
	description.componentSubType = kAudioUnitSubType_HALOutput;
	description.componentManufacturer = kAudioUnitManufacturer_Apple;
	AudioComponent component = AudioComponentFindNext(NULL, &description);
	if (component == NULL) {
		snprintf(info->error, sizeof(info->error), "no HAL output audio unit");
		ca_close(s);
		return NULL;
	}
	OSStatus status = AudioComponentInstanceNew(component, &s->unit);
	if (status != noErr) {
		s->unit = NULL;
		ca_set_error(info, "AudioComponentInstanceNew", status);
		ca_close(s);
		return NULL;
	}
	UInt32 enable_input = is_capture ? 1 : 0;
	UInt32 enable_output = is_capture ? 0 : 1;
	status = AudioUnitSetProperty(s->unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, CA_BUS_INPUT,
		&enable_input, sizeof(enable_input));
	if (status == noErr) {
		status = AudioUnitSetProperty(s->unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output,
			CA_BUS_OUTPUT, &enable_output, sizeof(enable_output));
	}
	if (status != noErr) {
		ca_set_error(info, "kAudioOutputUnitProperty_EnableIO", status);
		ca_close(s);
		return NULL;
	}
	status = ca_set_device(s, s->device);
	if (status != noErr) {
		ca_set_error(info, "kAudioOutputUnitProperty_CurrentDevice", status);
		ca_close(s);
		return NULL;
	}
	status = ca_set_format(s);
	if (status != noErr) {
		ca_set_error(info, "kAudioUnitProperty_StreamFormat", status);
		ca_close(s);
		return NULL;
	}
	int frames = period_frames > 0 ? period_frames : s->sample_rate * (period_ms > 0 ? period_ms : 10) / 1000;
	// IO buffer is in frames of the device rate
	if (device_rate > 0 && device_rate != s->sample_rate) {
		frames = (int)((int64_t)frames * device_rate / s->sample_rate);
	}
	int device_frames = ca_set_buffer_frames(s->device, frames > 0 ? frames : 512);
	UInt32 slice_frames = (UInt32)(device_frames > 4096 ? device_frames : 4096);
	AudioUnitSetProperty(s->unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0,
		&slice_frames, sizeof(slice_frames));
	AURenderCallbackStruct callback;
	callback.inputProcRefCon = s;
	if (is_capture) {
		callback.inputProc = ca_on_input;
		status = AudioUnitSetProperty(s->unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
			&callback, sizeof(callback));
	} else {
		callback.inputProc = ca_on_render;
		status = AudioUnitSetProperty(s->unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input,
			CA_BUS_OUTPUT, &callback, sizeof(callback));
	}
	if (status != noErr) {
		ca_set_error(info, "setting the render callback", status);
		ca_close(s);
		return NULL;
	}
	status = AudioUnitInitialize(s->unit);
	if (status != noErr) {
		ca_set_error(info, "AudioUnitInitialize", status);
		ca_close(s);
		return NULL;
	}
	UInt32 size = sizeof(slice_frames);
	if (AudioUnitGetProperty(s->unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0,
			&slice_frames, &size) != noErr) {
		slice_frames = 4096;
	}
	if (is_capture) {
		s->capture_frames_max = slice_frames;
		s->capture_data = (float *)calloc((size_t)slice_frames * (size_t)s->channels, sizeof(float));
		if (s->capture_data == NULL) {
			snprintf(info->error, sizeof(info->error), "out of memory");
			ca_close(s);
			return NULL;
		}
	}
	AudioObjectPropertyAddress address;
	if (s->is_default) {
		address = ca_address(
			is_capture ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
			kAudioObjectPropertyScopeGlobal);
		AudioObjectAddPropertyListener(kAudioObjectSystemObject, &address, ca_on_default_changed, s);
	} else {
		address = ca_address(kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal);
		AudioObjectAddPropertyListener(s->device, &address, ca_on_device_alive, s);
	}
	info->channels = s->channels;
	info->sample_rate = s->sample_rate;
	info->period_frames = device_rate > 0 && device_rate != s->sample_rate ?
		(int32_t)((int64_t)device_frames * s->sample_rate / device_rate) :
		device_frames;
	info->periods = periods > 0 ? periods : 3;
	ca_device_name(s->device, info->name, (int)sizeof(info->name));
	return s;
}

int32_t ca_start(void *stream) {
	CaStream *s = (CaStream *)stream;
	pthread_mutex_lock(&s->lock);
	OSStatus status = AudioOutputUnitStart(s->unit);
	s->is_started = status == noErr;
	pthread_mutex_unlock(&s->lock);
	return (int32_t)status;
}

int32_t ca_stop(void *stream) {
	CaStream *s = (CaStream *)stream;
	pthread_mutex_lock(&s->lock);
	OSStatus status = AudioOutputUnitStop(s->unit);
	s->is_started = 0;
	pthread_mutex_unlock(&s->lock);
	return (int32_t)status;
}
