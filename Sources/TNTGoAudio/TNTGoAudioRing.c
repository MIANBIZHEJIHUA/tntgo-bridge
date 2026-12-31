/* SPDX-License-Identifier: GPL-3.0-only */
#include "TNTGoAudioRing.h"

#include <errno.h>
#include <fcntl.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <syslog.h>
#include <unistd.h>

#define TNTGO_AUDIO_RING_MAGIC 0x54474D41u /* TGMA */
#define TNTGO_AUDIO_RING_VERSION 1u
#define TNTGO_AUDIO_RING_SHM_NAME "/tntgo_driver_audio_ring"
#define TNTGO_AUDIO_RING_FILE_PATH \
    "/Library/Preferences/Audio/Data/com.tntgo.macdriver.audio-ring.pcm"

struct TNTGoRing {
    _Atomic uint32_t magic;
    _Atomic uint32_t version;
    _Atomic uint32_t channels;
    _Atomic uint32_t sampleRate;
    _Atomic uint32_t capacityFrames;
    _Atomic uint32_t headerBytes;
    _Atomic uint64_t writeFrame;
    _Atomic uint64_t readFrame;
    _Atomic uint32_t heartbeat;
    _Atomic uint32_t overrunFrames;
    _Atomic uint32_t underrunFrames;
    _Atomic uint32_t driftFrames;
    _Atomic uint32_t flags;
    _Atomic uint32_t transport;
    _Atomic uint64_t producerSession;
    _Atomic uint64_t reserved[2];
    float data[TNTGO_AUDIO_RING_CAPACITY_FRAMES * TNTGO_AUDIO_RING_CHANNELS];
};

static size_t RingSize(void)
{
    return sizeof(struct TNTGoRing);
}

static uint64_t ProducerSessionStamp(void)
{
    struct timeval bootTime;
    int mib[2] = { CTL_KERN, KERN_BOOTTIME };
    size_t bootSize = sizeof(bootTime);
    if (sysctl(mib, 2, &bootTime, &bootSize, NULL, 0) == 0 && bootTime.tv_sec > 0) {
        struct mach_timebase_info timebase;
        mach_timebase_info(&timebase);
        uint64_t nanos = (uint64_t)mach_absolute_time()
            * (uint64_t)timebase.numer / (uint64_t)timebase.denom;
        return (uint64_t)bootTime.tv_sec * 1000000ULL + nanos / 1000ULL;
    }
    return (uint64_t)mach_absolute_time();
}

static void InitializeRing(struct TNTGoRing *ring, uint32_t transport)
{
    memset((void *)ring, 0, RingSize());
    atomic_store_explicit(&ring->version, TNTGO_AUDIO_RING_VERSION, memory_order_relaxed);
    atomic_store_explicit(&ring->channels, TNTGO_AUDIO_RING_CHANNELS, memory_order_relaxed);
    atomic_store_explicit(&ring->sampleRate, TNTGO_AUDIO_RING_SAMPLE_RATE, memory_order_relaxed);
    atomic_store_explicit(&ring->capacityFrames, TNTGO_AUDIO_RING_CAPACITY_FRAMES, memory_order_relaxed);
    atomic_store_explicit(&ring->headerBytes, (uint32_t)RingSize(), memory_order_relaxed);
    atomic_store_explicit(&ring->producerSession, ProducerSessionStamp(), memory_order_relaxed);
    atomic_store_explicit(&ring->transport, transport, memory_order_relaxed);
    atomic_store_explicit(&ring->magic, TNTGO_AUDIO_RING_MAGIC, memory_order_release);
}

static bool RingIsValid(const struct TNTGoRing *ring)
{
    if (ring == NULL) return false;
    return atomic_load_explicit(&ring->magic, memory_order_acquire) == TNTGO_AUDIO_RING_MAGIC
        && atomic_load_explicit(&ring->version, memory_order_relaxed) == TNTGO_AUDIO_RING_VERSION
        && atomic_load_explicit(&ring->channels, memory_order_relaxed) == TNTGO_AUDIO_RING_CHANNELS
        && atomic_load_explicit(&ring->sampleRate, memory_order_relaxed) == TNTGO_AUDIO_RING_SAMPLE_RATE
        && atomic_load_explicit(&ring->capacityFrames, memory_order_relaxed) == TNTGO_AUDIO_RING_CAPACITY_FRAMES
        && atomic_load_explicit(&ring->headerBytes, memory_order_relaxed) == (uint32_t)RingSize();
}

static struct TNTGoRing *MapFileDescriptor(int fd)
{
    void *mapped = mmap(NULL, RingSize(), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (mapped == MAP_FAILED) return NULL;
    return (struct TNTGoRing *)mapped;
}

static struct TNTGoRing *CreateSharedMemoryRing(void)
{
    int fd = shm_open(TNTGO_AUDIO_RING_SHM_NAME, O_CREAT | O_RDWR, 0666);
    if (fd < 0) return NULL;
    fchmod(fd, 0666);
    if (ftruncate(fd, (off_t)RingSize()) != 0) {
        close(fd);
        return NULL;
    }
    struct TNTGoRing *ring = MapFileDescriptor(fd);
    close(fd);
    return ring;
}

static struct TNTGoRing *CreateFileRing(void)
{
    int fd = open(TNTGO_AUDIO_RING_FILE_PATH, O_CREAT | O_RDWR, 0666);
    if (fd < 0) return NULL;
    fchmod(fd, 0666);
    if (ftruncate(fd, (off_t)RingSize()) != 0) {
        close(fd);
        return NULL;
    }
    struct TNTGoRing *ring = MapFileDescriptor(fd);
    close(fd);
    return ring;
}

static struct TNTGoRing *OpenExistingSharedMemoryRing(void)
{
    int fd = shm_open(TNTGO_AUDIO_RING_SHM_NAME, O_RDWR, 0666);
    if (fd < 0) return NULL;
    struct stat status;
    if (fstat(fd, &status) != 0 || (size_t)status.st_size < RingSize()) {
        close(fd);
        return NULL;
    }
    struct TNTGoRing *ring = MapFileDescriptor(fd);
    close(fd);
    if (ring != NULL && !RingIsValid(ring)) {
        munmap((void *)ring, RingSize());
        return NULL;
    }
    return ring;
}

static struct TNTGoRing *OpenExistingFileRing(void)
{
    int fd = open(TNTGO_AUDIO_RING_FILE_PATH, O_RDWR, 0666);
    if (fd < 0) return NULL;
    struct stat status;
    if (fstat(fd, &status) != 0 || (size_t)status.st_size < RingSize()) {
        close(fd);
        return NULL;
    }
    struct TNTGoRing *ring = MapFileDescriptor(fd);
    close(fd);
    if (ring != NULL && !RingIsValid(ring)) {
        munmap((void *)ring, RingSize());
        return NULL;
    }
    return ring;
}

TNTGoRing *tntgo_audio_ring_create(void)
{
    // A POSIX shared-memory object outlives the plug-in process. Remove any
    // object left by an earlier load before creating a fresh ring; otherwise a
    // restarted audio driver helper can inherit an inaccessible stale object
    // and fail with EPERM while the app is still attached to the old ring.
    if (shm_unlink(TNTGO_AUDIO_RING_SHM_NAME) != 0 && errno != ENOENT) {
        syslog(LOG_ERR, "TNTGoAudioRing: could not unlink stale shared ring (errno=%d)", errno);
    }
    if (unlink(TNTGO_AUDIO_RING_FILE_PATH) != 0 && errno != ENOENT) {
        // The audio helper's sandbox usually denies this path; the shared
        // memory backend above is the primary one and has just been cleared.
    }
    struct TNTGoRing *ring = CreateSharedMemoryRing();
    if (ring != NULL) {
        InitializeRing(ring, TNTGO_AUDIO_RING_TRANSPORT_SHM);
        return (TNTGoRing *)ring;
    }
    ring = CreateFileRing();
    if (ring != NULL) {
        InitializeRing(ring, TNTGO_AUDIO_RING_TRANSPORT_FILE);
        return (TNTGoRing *)ring;
    }
    syslog(LOG_ERR, "TNTGoAudioRing: could not create shared or file ring (errno=%d)", errno);
    return NULL;
}

TNTGoRing *tntgo_audio_ring_attach(void)
{
    struct TNTGoRing *shmRing = OpenExistingSharedMemoryRing();
    struct TNTGoRing *fileRing = OpenExistingFileRing();
    if (shmRing != NULL && fileRing != NULL) {
        uint64_t shmSession = atomic_load_explicit(&shmRing->producerSession, memory_order_relaxed);
        uint64_t fileSession = atomic_load_explicit(&fileRing->producerSession, memory_order_relaxed);
        if (fileSession > shmSession) {
            munmap((void *)shmRing, RingSize());
            return (TNTGoRing *)fileRing;
        }
        munmap((void *)fileRing, RingSize());
        return (TNTGoRing *)shmRing;
    }
    if (shmRing != NULL) return (TNTGoRing *)shmRing;
    if (fileRing != NULL) return (TNTGoRing *)fileRing;
    return NULL;
}

void tntgo_audio_ring_release(TNTGoRing *ring)
{
    if (ring == NULL) return;
    munmap((void *)ring, RingSize());
}

uint32_t tntgo_audio_ring_write_frames(TNTGoRing *opaque,
                                       const float *source,
                                       uint32_t frames,
                                       float gain)
{
    if (opaque == NULL || source == NULL || frames == 0) return 0;
    struct TNTGoRing *ring = (struct TNTGoRing *)opaque;
    if (!RingIsValid(ring)) return 0;

    uint64_t write = atomic_load_explicit(&ring->writeFrame, memory_order_relaxed);
    uint64_t read = atomic_load_explicit(&ring->readFrame, memory_order_acquire);
    if (write < read) write = read;
    uint64_t used64 = write - read;
    uint32_t used = used64 > TNTGO_AUDIO_RING_CAPACITY_FRAMES
        ? TNTGO_AUDIO_RING_CAPACITY_FRAMES : (uint32_t)used64;
    uint32_t freeFrames = TNTGO_AUDIO_RING_CAPACITY_FRAMES - used;
    uint32_t count = frames < freeFrames ? frames : freeFrames;
    if (count < frames) {
        atomic_fetch_add_explicit(&ring->overrunFrames, frames - count, memory_order_relaxed);
    }
    if (count == 0) return 0;

    if (gain == 0.0f) {
        for (uint32_t i = 0; i < count; i++) {
            size_t dst = (size_t)((write + i) & (uint64_t)(TNTGO_AUDIO_RING_CAPACITY_FRAMES - 1))
                * TNTGO_AUDIO_RING_CHANNELS;
            ring->data[dst] = 0.0f;
            ring->data[dst + 1] = 0.0f;
        }
    } else {
        for (uint32_t i = 0; i < count; i++) {
            size_t src = (size_t)i * TNTGO_AUDIO_RING_CHANNELS;
            size_t dst = (size_t)((write + i) & (uint64_t)(TNTGO_AUDIO_RING_CAPACITY_FRAMES - 1))
                * TNTGO_AUDIO_RING_CHANNELS;
            ring->data[dst] = source[src] * gain;
            ring->data[dst + 1] = source[src + 1] * gain;
        }
    }
    atomic_store_explicit(&ring->writeFrame, write + count, memory_order_release);
    return count;
}

void tntgo_audio_ring_note_cycle(TNTGoRing *opaque, uint32_t flags)
{
    if (opaque == NULL) return;
    struct TNTGoRing *ring = (struct TNTGoRing *)opaque;
    atomic_store_explicit(&ring->flags, flags, memory_order_relaxed);
    atomic_fetch_add_explicit(&ring->heartbeat, 1, memory_order_relaxed);
}

uint32_t tntgo_audio_ring_read_frames_with_backlog(TNTGoRing *opaque,
                                                   float *destination,
                                                   uint32_t frames,
                                                   uint32_t maxBacklogFrames)
{
    if (opaque == NULL || destination == NULL || frames == 0) return 0;
    struct TNTGoRing *ring = (struct TNTGoRing *)opaque;
    if (!RingIsValid(ring)) return 0;

    uint64_t write = atomic_load_explicit(&ring->writeFrame, memory_order_acquire);
    uint64_t read = atomic_load_explicit(&ring->readFrame, memory_order_acquire);
    if (write < read) {
        read = write;
        atomic_store_explicit(&ring->readFrame, read, memory_order_release);
    }
    uint64_t available = write - read;
    if (available > TNTGO_AUDIO_RING_CAPACITY_FRAMES) {
        uint64_t skip = available - TNTGO_AUDIO_RING_CAPACITY_FRAMES;
        read += skip;
        available = TNTGO_AUDIO_RING_CAPACITY_FRAMES;
        atomic_fetch_add_explicit(&ring->driftFrames, (uint32_t)skip, memory_order_relaxed);
    }
    if (maxBacklogFrames > 0 && available > maxBacklogFrames) {
        uint64_t skip = available - maxBacklogFrames;
        read += skip;
        available = maxBacklogFrames;
        atomic_fetch_add_explicit(&ring->driftFrames, (uint32_t)skip, memory_order_relaxed);
    }

    uint32_t toRead = available < frames ? (uint32_t)available : frames;
    for (uint32_t i = 0; i < toRead; i++) {
        size_t src = (size_t)((read + i) & (uint64_t)(TNTGO_AUDIO_RING_CAPACITY_FRAMES - 1))
            * TNTGO_AUDIO_RING_CHANNELS;
        size_t dst = (size_t)i * TNTGO_AUDIO_RING_CHANNELS;
        destination[dst] = ring->data[src];
        destination[dst + 1] = ring->data[src + 1];
    }
    if (toRead < frames) {
        memset(destination + (size_t)toRead * TNTGO_AUDIO_RING_CHANNELS,
               0,
               (size_t)(frames - toRead) * TNTGO_AUDIO_RING_CHANNELS * sizeof(float));
        atomic_fetch_add_explicit(&ring->underrunFrames, frames - toRead, memory_order_relaxed);
    }
    atomic_store_explicit(&ring->readFrame, read + toRead, memory_order_release);
    return toRead;
}

void tntgo_audio_ring_seek_to_write_head(TNTGoRing *opaque)
{
    if (opaque == NULL) return;
    struct TNTGoRing *ring = (struct TNTGoRing *)opaque;
    uint64_t write = atomic_load_explicit(&ring->writeFrame, memory_order_acquire);
    atomic_store_explicit(&ring->readFrame, write, memory_order_release);
}

uint32_t tntgo_audio_ring_transport(const TNTGoRing *opaque)
{
    if (opaque == NULL) return TNTGO_AUDIO_RING_TRANSPORT_NONE;
    const struct TNTGoRing *ring = (const struct TNTGoRing *)opaque;
    return atomic_load_explicit(&ring->transport, memory_order_relaxed);
}

uint32_t tntgo_audio_ring_load_flags(const TNTGoRing *opaque)
{
    if (opaque == NULL) return 0;
    const struct TNTGoRing *ring = (const struct TNTGoRing *)opaque;
    return atomic_load_explicit(&ring->flags, memory_order_relaxed);
}

uint32_t tntgo_audio_ring_load_heartbeat(const TNTGoRing *opaque)
{
    if (opaque == NULL) return 0;
    const struct TNTGoRing *ring = (const struct TNTGoRing *)opaque;
    return atomic_load_explicit(&ring->heartbeat, memory_order_relaxed);
}

uint64_t tntgo_audio_ring_load_overrun(const TNTGoRing *opaque)
{
    if (opaque == NULL) return 0;
    const struct TNTGoRing *ring = (const struct TNTGoRing *)opaque;
    return atomic_load_explicit(&ring->overrunFrames, memory_order_relaxed);
}

uint64_t tntgo_audio_ring_load_underrun(const TNTGoRing *opaque)
{
    if (opaque == NULL) return 0;
    const struct TNTGoRing *ring = (const struct TNTGoRing *)opaque;
    return atomic_load_explicit(&ring->underrunFrames, memory_order_relaxed);
}

uint64_t tntgo_audio_ring_load_drift(const TNTGoRing *opaque)
{
    if (opaque == NULL) return 0;
    const struct TNTGoRing *ring = (const struct TNTGoRing *)opaque;
    return atomic_load_explicit(&ring->driftFrames, memory_order_relaxed);
}

uint64_t tntgo_audio_ring_load_write_frame(const TNTGoRing *opaque)
{
    if (opaque == NULL) return 0;
    const struct TNTGoRing *ring = (const struct TNTGoRing *)opaque;
    return atomic_load_explicit(&ring->writeFrame, memory_order_relaxed);
}

uint64_t tntgo_audio_ring_load_read_frame(const TNTGoRing *opaque)
{
    if (opaque == NULL) return 0;
    const struct TNTGoRing *ring = (const struct TNTGoRing *)opaque;
    return atomic_load_explicit(&ring->readFrame, memory_order_relaxed);
}
