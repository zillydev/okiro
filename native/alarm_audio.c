#include <AudioToolbox/AudioToolbox.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

enum {
    RATE = 48000, PULSE = RATE * 130 / 1000, GAP = RATE * 70 / 1000,
    FADE = RATE * 5 / 1000, FRAMES = PULSE * 3 + GAP * 2
};

static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
static int busy, canceled;

static uint64_t monotonic_ms(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1000000;
}

static void log_trigger(void) {
    const char *path = getenv("OKIRO_SOUND_LOG");
    if (!path || !*path) return;
    char line[48];
    int length = snprintf(line, sizeof(line), "alarm %llu\n", (unsigned long long)monotonic_ms());
    int fd = open(path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | O_NONBLOCK, 0600);
    if (fd < 0) return;
    for (int offset = 0; offset < length;) {
        ssize_t n = write(fd, line + offset, (size_t)(length - offset));
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        offset += (int)n;
    }
    close(fd);
}

static void synthesize(int16_t *pcm) {
    memset(pcm, 0, FRAMES * sizeof(*pcm));
    for (int i = 0; i < PULSE; ++i) {
        double phase = 2.0 * M_PI * i / RATE;
        double gain = fmin(1.0, fmin(i, PULSE - 1 - i) / FADE);
        double wave = sin(2000 * phase) + sin(2637 * phase);
        int16_t sample = (int16_t)lrint(0.46 * INT16_MAX * gain * wave);
        for (int pulse = 0; pulse < 3; ++pulse) pcm[pulse * (PULSE + GAP) + i] = sample;
    }
}

// Buffer return can precede audible completion. The worker owns the queue through drain and disposal.
static void buffer_returned(void *context, AudioQueueRef queue, AudioQueueBufferRef buffer) {
    (void)context;
    (void)queue;
    (void)buffer;
}

static int wait_for_cancel(long milliseconds) {
    pthread_mutex_lock(&mutex);
    if (!canceled && milliseconds > 0) {
        struct timespec delay = {0, milliseconds * 1000000};
        pthread_cond_timedwait_relative_np(&changed, &mutex, &delay);
    }
    int stop = canceled;
    pthread_mutex_unlock(&mutex);
    return stop;
}

static void play_burst(void) {
    const AudioStreamBasicDescription format = {
        .mSampleRate = RATE,
        .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
        .mBytesPerPacket = sizeof(int16_t),
        .mFramesPerPacket = 1,
        .mBytesPerFrame = sizeof(int16_t),
        .mChannelsPerFrame = 1,
        .mBitsPerChannel = 16
    };
    AudioQueueRef queue = NULL;
    AudioQueueBufferRef buffer = NULL;
    const UInt32 bytes = FRAMES * sizeof(int16_t);
    if (wait_for_cancel(0) || AudioQueueNewOutput(&format, buffer_returned, NULL, NULL, NULL, 0, &queue)) return;
    if (AudioQueueAllocateBuffer(queue, bytes, &buffer)) goto dispose;
    synthesize(buffer->mAudioData);
    buffer->mAudioDataByteSize = bytes;
    if (AudioQueueEnqueueBuffer(queue, buffer, 0, NULL) || wait_for_cancel(0) || AudioQueueStart(queue, NULL))
        goto dispose;

    // A graceful stop drains the single queued buffer. Bound the wait if an output device disappears.
    if (!wait_for_cancel(0) && !AudioQueueStop(queue, false)) {
        uint64_t deadline = monotonic_ms() + 2000;
        long delay = FRAMES * 1000 / RATE;
        while (!wait_for_cancel(delay) && monotonic_ms() < deadline) {
            UInt32 running = 0, size = sizeof(running);
            if (AudioQueueGetProperty(queue, kAudioQueueProperty_IsRunning, &running, &size)) break;
            if (!running) goto dispose;
            delay = 10;
        }
    }
    AudioQueueStop(queue, true);
dispose:
    AudioQueueDispose(queue, true);
}

static void *worker(void *unused) {
    (void)unused;
    play_burst();
    pthread_mutex_lock(&mutex);
    busy = 0;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&mutex);
    return NULL;
}

static void start_burst(void) {
    pthread_mutex_lock(&mutex);
    if (!busy) {
        pthread_t thread;
        canceled = 0;
        if (!pthread_create(&thread, NULL, worker, NULL)) {
            busy = 1;
            pthread_detach(thread);
        }
    }
    pthread_mutex_unlock(&mutex);
}

void okiro_alarm_trigger(void) {
    log_trigger();
    const char *mute = getenv("OKIRO_NO_SOUND");
    if (mute && !strcmp(mute, "1")) return;
    start_burst();
}

void okiro_alarm_cancel(void) {
    pthread_mutex_lock(&mutex);
    canceled = 1;
    pthread_cond_broadcast(&changed);
    // A stalled device must not hold up shutdown. Only the worker clears busy after disposal.
    uint64_t deadline = monotonic_ms() + 1000;
    while (busy) {
        uint64_t now = monotonic_ms();
        if (now >= deadline) break;
        long remaining = (long)(deadline - now);
        struct timespec delay = {remaining / 1000, (remaining % 1000) * 1000000};
        if (pthread_cond_timedwait_relative_np(&changed, &mutex, &delay) != 0) break;
    }
    pthread_mutex_unlock(&mutex);
}
