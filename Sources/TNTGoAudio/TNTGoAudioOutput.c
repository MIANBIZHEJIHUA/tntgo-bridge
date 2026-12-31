/* SPDX-License-Identifier: GPL-3.0-only */
#include "TNTGoAudioOutput.h"

#include <AudioToolbox/AudioToolbox.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct TNTGoAudioOutput {
    AudioUnit unit;
    TNTGoRing *ring;
    bool started;
    atomic_ullong framesPlayed;
};

static OSStatus RenderFrames(void *context,
                             AudioUnitRenderActionFlags *flags,
                             const AudioTimeStamp *timestamp,
                             UInt32 busNumber,
                             UInt32 frameCount,
                             AudioBufferList *data)
{
    (void)flags;
    (void)timestamp;
    (void)busNumber;
    TNTGoAudioOutputRef output = (TNTGoAudioOutputRef)context;
    if (output == NULL || output->ring == NULL || data == NULL || frameCount == 0) return noErr;

    for (UInt32 index = 0; index < data->mNumberBuffers; index++) {
        AudioBuffer *buffer = &data->mBuffers[index];
        if (buffer->mData == NULL) continue;
        if (index == 0 && buffer->mNumberChannels == TNTGO_AUDIO_RING_CHANNELS
            && buffer->mDataByteSize >= frameCount * TNTGO_AUDIO_RING_CHANNELS * sizeof(float)) {
            float *destination = (float *)buffer->mData;
            uint32_t copied = tntgo_audio_ring_read_frames_with_backlog(
                output->ring, destination, frameCount, TNTGO_AUDIO_RING_TARGET_BACKLOG_FRAMES);
            if (copied < frameCount) {
                memset(destination + (size_t)copied * TNTGO_AUDIO_RING_CHANNELS,
                       0,
                       (size_t)(frameCount - copied) * TNTGO_AUDIO_RING_CHANNELS * sizeof(float));
            }
            atomic_fetch_add_explicit(&output->framesPlayed, copied, memory_order_relaxed);
        } else {
            memset(buffer->mData, 0, buffer->mDataByteSize);
        }
    }
    return noErr;
}

static OSStatus MakeOutputUnit(AudioUnit *unit)
{
    AudioComponentDescription description = {
        .componentType = kAudioUnitType_Output,
        .componentSubType = kAudioUnitSubType_HALOutput,
        .componentManufacturer = kAudioUnitManufacturer_Apple,
        .componentFlags = 0,
        .componentFlagsMask = 0,
    };
    AudioComponent component = AudioComponentFindNext(NULL, &description);
    if (component == NULL) return kAudioUnitErr_FailedInitialization;
    return AudioComponentInstanceNew(component, unit);
}

static void DestroyOutput(TNTGoAudioOutputRef output)
{
    if (output == NULL) return;
    if (output->unit != NULL) {
        if (output->started) {
            AudioOutputUnitStop(output->unit);
            output->started = false;
        }
        AudioUnitUninitialize(output->unit);
        AudioComponentInstanceDispose(output->unit);
        output->unit = NULL;
    }
    free(output);
}

OSStatus TNTGoAudioOutputStart(AudioDeviceID physicalOutputDevice,
                               TNTGoRing *ring,
                               TNTGoAudioOutputRef *outRef)
{
    if (outRef == NULL) return kAudio_ParamError;
    *outRef = NULL;
    if (physicalOutputDevice == kAudioObjectUnknown || ring == NULL) return kAudio_ParamError;

    TNTGoAudioOutputRef output = calloc(1, sizeof(struct TNTGoAudioOutput));
    if (output == NULL) return kAudio_MemFullError;
    output->ring = ring;
    atomic_init(&output->framesPlayed, 0);

    OSStatus status = MakeOutputUnit(&output->unit);
    if (status != noErr) { DestroyOutput(output); return status; }

    UInt32 enable = 1;
    UInt32 disable = 0;
    status = AudioUnitSetProperty(output->unit, kAudioOutputUnitProperty_EnableIO,
                                  kAudioUnitScope_Output, 0, &enable, sizeof(enable));
    if (status == noErr) {
        status = AudioUnitSetProperty(output->unit, kAudioOutputUnitProperty_EnableIO,
                                      kAudioUnitScope_Input, 1, &disable, sizeof(disable));
    }
    if (status == noErr) {
        status = AudioUnitSetProperty(output->unit, kAudioOutputUnitProperty_CurrentDevice,
                                      kAudioUnitScope_Global, 0,
                                      &physicalOutputDevice, sizeof(physicalOutputDevice));
    }
    AudioStreamBasicDescription format = {
        .mSampleRate = TNTGO_AUDIO_RING_SAMPLE_RATE,
        .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
            | kAudioFormatFlagsNativeEndian,
        .mBytesPerPacket = sizeof(float) * TNTGO_AUDIO_RING_CHANNELS,
        .mFramesPerPacket = 1,
        .mBytesPerFrame = sizeof(float) * TNTGO_AUDIO_RING_CHANNELS,
        .mChannelsPerFrame = TNTGO_AUDIO_RING_CHANNELS,
        .mBitsPerChannel = 32,
        .mReserved = 0,
    };
    if (status == noErr) {
        status = AudioUnitSetProperty(output->unit, kAudioUnitProperty_StreamFormat,
                                      kAudioUnitScope_Input, 0, &format, sizeof(format));
    }
    if (status == noErr) {
        AURenderCallbackStruct callback = { RenderFrames, output };
        status = AudioUnitSetProperty(output->unit, kAudioUnitProperty_SetRenderCallback,
                                      kAudioUnitScope_Input, 0, &callback, sizeof(callback));
    }
    if (status == noErr) status = AudioUnitInitialize(output->unit);
    if (status == noErr) status = AudioOutputUnitStart(output->unit);
    if (status != noErr) {
        DestroyOutput(output);
        return status;
    }
    output->started = true;
    *outRef = output;
    return noErr;
}

void TNTGoAudioOutputStop(TNTGoAudioOutputRef ref)
{
    DestroyOutput(ref);
}

uint64_t TNTGoAudioOutputFramesPlayed(TNTGoAudioOutputRef ref)
{
    if (ref == NULL) return 0;
    return atomic_load_explicit(&ref->framesPlayed, memory_order_relaxed);
}
