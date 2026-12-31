/* SPDX-License-Identifier: GPL-3.0-only */
#ifndef TNTGO_AUDIO_OUTPUT_H
#define TNTGO_AUDIO_OUTPUT_H

#include <CoreAudio/CoreAudio.h>
#include "TNTGoAudioRing.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct TNTGoAudioOutput *TNTGoAudioOutputRef;

OSStatus TNTGoAudioOutputStart(AudioDeviceID physicalOutputDevice,
                               TNTGoRing *ring,
                               TNTGoAudioOutputRef *outRef);
void TNTGoAudioOutputStop(TNTGoAudioOutputRef ref);
uint64_t TNTGoAudioOutputFramesPlayed(TNTGoAudioOutputRef ref);

#ifdef __cplusplus
}
#endif

#endif
