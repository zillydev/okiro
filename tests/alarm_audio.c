#include <AudioToolbox/AudioToolbox.h>
#include <assert.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int16_t pcm[25440];
static AudioQueueBuffer storage = {.mAudioDataBytesCapacity = sizeof(pcm), .mAudioData = pcm};
static AudioQueueRef fake = (AudioQueueRef)&storage;
static AudioQueueOutputCallback returned;
static atomic_int created, started, stopped, disposed, draining;
static atomic_int block_start;
static int allocation_error;

static OSStatus create_queue(const AudioStreamBasicDescription *format, AudioQueueOutputCallback callback,
                             void *context, CFRunLoopRef loop, CFStringRef mode, UInt32 flags, AudioQueueRef *queue) {
    assert(format->mSampleRate == 48000 && format->mChannelsPerFrame == 1 && format->mBitsPerChannel == 16);
    assert(!context && !loop && !mode && !flags && callback);
    returned = callback;
    *queue = fake;
    ++created;
    return 0;
}

static OSStatus allocate_buffer(AudioQueueRef queue, UInt32 bytes, AudioQueueBufferRef *buffer) {
    assert(queue == fake && bytes == sizeof(pcm));
    *buffer = &storage;
    return allocation_error;
}

static OSStatus enqueue(AudioQueueRef queue, AudioQueueBufferRef buffer, UInt32 packets,
                        const AudioStreamPacketDescription *descriptions) {
    assert(queue == fake && buffer == &storage && buffer->mAudioDataByteSize == sizeof(pcm));
    assert(!packets && !descriptions);
    return 0;
}

static OSStatus start_queue(AudioQueueRef queue, const AudioTimeStamp *time) {
    assert(queue == fake && !time);
    ++started;
    // The watchdog lets a stuck cancellation fail the test without hanging the suite.
    for (int i = 0; block_start && i < 3000; ++i) usleep(1000);
    return 0;
}

static OSStatus stop_queue(AudioQueueRef queue, Boolean immediate) {
    assert(queue == fake);
    if (immediate) ++stopped;
    else {
        returned(NULL, queue, &storage);
        ++draining;
    }
    return 0;
}

static OSStatus get_property(AudioQueueRef queue, AudioQueuePropertyID property, void *value, UInt32 *size) {
    assert(queue == fake && property == kAudioQueueProperty_IsRunning && *size == sizeof(UInt32));
    *(UInt32 *)value = 0;
    return 0;
}

static OSStatus dispose_queue(AudioQueueRef queue, Boolean immediate) {
    assert(queue == fake && immediate);
    ++disposed;
    return 0;
}

// The test links without AudioToolbox. Any unmocked device operation fails at link time.
#define AudioQueueNewOutput create_queue
#define AudioQueueAllocateBuffer allocate_buffer
#define AudioQueueEnqueueBuffer enqueue
#define AudioQueueStart start_queue
#define AudioQueueStop stop_queue
#define AudioQueueGetProperty get_property
#define AudioQueueDispose dispose_queue
#include "../native/alarm_audio.c"

static void wait_until(atomic_int *value, int target) {
    for (int i = 0; i < 2000 && *value < target; ++i) usleep(1000);
    assert(*value == target);
}

static void check_pcm(void) {
    for (int pulse = 0; pulse < 3; ++pulse) {
        int peak = 0;
        int base = pulse * (PULSE + GAP);
        assert(!pcm[base] && !pcm[base + PULSE - 1]);
        for (int i = 0; i < PULSE; ++i) {
            int sample = abs(pcm[base + i]);
            if (sample > peak) peak = sample;
            if (i < FADE) assert(sample <= 1 + 30147 * i / FADE);
            if (i >= PULSE - FADE) assert(sample <= 1 + 30147 * (PULSE - 1 - i) / FADE);
        }
        assert(peak > 29500 && peak <= 30147);
        if (pulse < 2) for (int i = 0; i < GAP; ++i) assert(!pcm[base + PULSE + i]);
    }
}

static void check_blocked_start(void) {
    int starts = started, releases = disposed, stops = stopped;
    block_start = 1;
    start_burst();
    wait_until(&started, starts + 1);
    uint64_t begin = monotonic_ms();
    okiro_alarm_cancel();
    uint64_t elapsed = monotonic_ms() - begin;
    printf("Cancellation during blocked queue startup took %llu ms\n", (unsigned long long)elapsed);
    assert(elapsed >= 900 && elapsed < 1500 && disposed == releases);
    pthread_mutex_lock(&mutex);
    assert(busy && canceled);
    pthread_mutex_unlock(&mutex);

    start_burst();
    block_start = 0;
    wait_until(&disposed, releases + 1);
    okiro_alarm_cancel();
    pthread_mutex_lock(&mutex);
    assert(!busy);
    pthread_mutex_unlock(&mutex);
    assert(started == starts + 1 && stopped == stops + 1 && created == disposed);
}

int main(void) {
    assert(getenv("OKIRO_NO_SOUND") && !strcmp(getenv("OKIRO_NO_SOUND"), "1"));
    okiro_alarm_trigger();
    okiro_alarm_cancel();
    assert(!created);
    start_burst();
    wait_until(&draining, 1);
    for (int i = 0; i < 100; ++i) start_burst();
    okiro_alarm_cancel();
    assert(created == 1 && started == 1 && stopped == 1 && disposed == 1);
    check_pcm();
    start_burst();
    wait_until(&disposed, 2);
    okiro_alarm_cancel();
    assert(started == 2 && stopped == 1);
    check_blocked_start();
    allocation_error = 1;
    start_burst();
    wait_until(&disposed, 4);
    okiro_alarm_cancel();
    assert(started == 3 && created == disposed);
    puts("Alarm PCM and simulated queue passed (mute, coalescing, cancellation, drain and allocation failure)");
    return 0;
}
