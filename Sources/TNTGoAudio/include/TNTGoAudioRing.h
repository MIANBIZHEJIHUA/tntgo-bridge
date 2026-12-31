/* SPDX-License-Identifier: GPL-3.0-only */
#ifndef TNTGO_AUDIO_RING_H
#define TNTGO_AUDIO_RING_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TNTGO_AUDIO_RING_SAMPLE_RATE 48000u
#define TNTGO_AUDIO_RING_CHANNELS 2u
#define TNTGO_AUDIO_RING_CAPACITY_FRAMES 32768u
#define TNTGO_AUDIO_RING_TARGET_BACKLOG_FRAMES 2048u

enum {
    TNTGO_AUDIO_RING_TRANSPORT_NONE = 0,
    TNTGO_AUDIO_RING_TRANSPORT_SHM = 1,
    TNTGO_AUDIO_RING_TRANSPORT_FILE = 2,
};

#define TNTGO_RING_FLAG_MUTED 1u

typedef struct TNTGoRing TNTGoRing;

/* Producer side (HAL plug-in). Creates or resets the shared ring. */
TNTGoRing *tntgo_audio_ring_create(void);

/* Consumer side (app). Returns NULL until the driver has created the ring. */
TNTGoRing *tntgo_audio_ring_attach(void);
void tntgo_audio_ring_release(TNTGoRing *ring);

/* Producer: appends interleaved stereo float32 frames after applying gain. */
uint32_t tntgo_audio_ring_write_frames(TNTGoRing *ring,
                                       const float *source,
                                       uint32_t frames,
                                       float gain);
void tntgo_audio_ring_note_cycle(TNTGoRing *ring, uint32_t flags);

/* Consumer: reads frames, drops the oldest audio above maxBacklogFrames,
 * and zero-fills any missing tail. */
uint32_t tntgo_audio_ring_read_frames_with_backlog(TNTGoRing *ring,
                                                   float *destination,
                                                   uint32_t frames,
                                                   uint32_t maxBacklogFrames);

/* Consumer: discards audio that accumulated before this route started. */
void tntgo_audio_ring_seek_to_write_head(TNTGoRing *ring);

uint32_t tntgo_audio_ring_transport(const TNTGoRing *ring);
uint32_t tntgo_audio_ring_load_flags(const TNTGoRing *ring);
uint32_t tntgo_audio_ring_load_heartbeat(const TNTGoRing *ring);
uint64_t tntgo_audio_ring_load_overrun(const TNTGoRing *ring);
uint64_t tntgo_audio_ring_load_underrun(const TNTGoRing *ring);
uint64_t tntgo_audio_ring_load_drift(const TNTGoRing *ring);
uint64_t tntgo_audio_ring_load_write_frame(const TNTGoRing *ring);
uint64_t tntgo_audio_ring_load_read_frame(const TNTGoRing *ring);

#ifdef __cplusplus
}
#endif

#endif
