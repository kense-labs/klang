/* Record the production SDL callback while playing silent looping PCM. */
#include <SDL3/SDL.h>
#include <assert.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#ifdef __APPLE__
#include <CoreAudio/CoreAudio.h>
#include <stdatomic.h>
#endif

enum { MAX_CALLBACKS = 16384 };
typedef struct {
    uint64_t started_ns, elapsed_ns;
    uint64_t requested_frames, submitted_frames;
} callback_sample;

static struct {
    SDL_AudioStreamCallback callback;
    callback_sample samples[MAX_CALLBACKS];
    size_t count;
    int submitted;
    size_t late, incomplete;
    uint64_t requested_frames, submitted_frames;
    bool enabled;
} probe;

static bool put_data(SDL_AudioStream *stream, const void *data, int len) {
    bool written = SDL_PutAudioStreamData(stream, data, len);
    if (written) probe.submitted += len;
    return written;
}

static void SDLCALL observe_callback(void *userdata, SDL_AudioStream *stream, int additional, int total) {
    bool record = probe.enabled && additional > 0 && probe.count < MAX_CALLBACKS;
    probe.submitted = 0;
    uint64_t start = record ? SDL_GetTicksNS() : 0;
    probe.callback(userdata, stream, additional, total);
    if (record) {
        uint64_t elapsed = SDL_GetTicksNS() - start;
        uint64_t frames = ((uint64_t)additional + 7) / 8;
        uint64_t submitted = (uint64_t)probe.submitted / 8;
        probe.samples[probe.count++] = (callback_sample){start, elapsed, frames, submitted};
        probe.late += elapsed > frames * UINT64_C(1000000000) / 48000;
        probe.incomplete += probe.submitted < additional;
        probe.requested_frames += frames;
        probe.submitted_frames += submitted;
    }
}

static SDL_AudioStream *open_device(SDL_AudioDeviceID device, const SDL_AudioSpec *spec,
                                    SDL_AudioStreamCallback callback, void *userdata) {
    assert(spec->format == SDL_AUDIO_F32 && spec->channels == 2 && spec->freq == 48000);
    probe.callback = callback;
    return SDL_OpenAudioDeviceStream(device, spec, observe_callback, userdata);
}

#define SDL_OpenAudioDeviceStream open_device
#define SDL_PutAudioStreamData put_data
#include "../../packages/gfx/src/audio/audio.c"
#undef SDL_PutAudioStreamData
#undef SDL_OpenAudioDeviceStream

#ifdef __APPLE__
static atomic_uint overloads;

static OSStatus device_overload(AudioObjectID device, UInt32 count,
                                 const AudioObjectPropertyAddress addresses[], void *context) {
    (void)device; (void)count; (void)addresses; (void)context;
    atomic_fetch_add_explicit(&overloads, 1, memory_order_relaxed);
    return 0;
}
#endif

static int compare_ns(const void *left, const void *right) {
    uint64_t a = ((const callback_sample *)left)->elapsed_ns;
    uint64_t b = ((const callback_sample *)right)->elapsed_ns;
    return (a > b) - (a < b);
}

static bool save_samples(const char *path) {
    FILE *file = fopen(path, "w");
    if (!file) return false;
    fputs("started_ns,elapsed_ns,requested_frames,submitted_frames\n", file);
    uint64_t origin = probe.samples[0].started_ns;
    for (size_t i = 0; i < probe.count; i++) {
        const callback_sample *s = &probe.samples[i];
        fprintf(file, "%" PRIu64 ",%" PRIu64 ",%" PRIu64 ",%" PRIu64 "\n",
                s->started_ns - origin, s->elapsed_ns, s->requested_frames, s->submitted_frames);
    }
    bool ok = !ferror(file);
    return fclose(file) == 0 && ok;
}

int main(int argc, char **argv) {
    if (argc < 4 || argc > 5) return 2;
    int voices = atoi(argv[1]), millis = atoi(argv[2]), source_rate = atoi(argv[3]);
    if (voices < 1 || voices > AUDIO_VOICES || millis < 1000 || millis > 60000 ||
        source_rate < 8000 || source_rate > 192000) return 2;
    if (!k_audio_open(48000, 0)) { fprintf(stderr, "%s\n", audio.error); return 1; }
    SDL_AudioDeviceID device = SDL_GetAudioStreamDevice(audio.stream);
    const char *name = SDL_GetAudioDeviceName(device);
    printf("device=%s\ndriver=%s\n", name ? name : "unknown", SDL_GetCurrentAudioDriver());
    SDL_AudioSpec fmt;
    int period = 0;
    if (!SDL_GetAudioDeviceFormat(device, &fmt, &period)) return 1;
    printf("device_rate=%d\nperiod_frames=%d\n", fmt.freq, period);

#ifdef __APPLE__
    AudioObjectPropertyAddress property = {kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    AudioDeviceID default_device;
    UInt32 size = sizeof(default_device);
    bool monitoring = AudioObjectGetPropertyData(kAudioObjectSystemObject, &property, 0, NULL,
                                                 &size, &default_device) == 0;
    property.mSelector = kAudioDeviceProcessorOverload;
    monitoring = monitoring && AudioObjectAddPropertyListener(default_device, &property, device_overload, NULL) == 0;
#endif

    static float silent[4093 * 2];
    k_audio_sound sound = k_audio_create_sound((k_audio_f32_slice){silent, 4093 * 2}, source_rate, 2);
    if (!sound.id) return 1;
    for (int i = 0; i < voices; i++) {
        float pan = (float)((i % 9) - 4) / 4.0f;
        if (!k_audio_play(sound, 0.25f, pan, 1.0f, 1).id) return 1;
    }
    SDL_Delay(250);
    SDL_LockAudioStream(audio.stream);
#ifdef __APPLE__
    if (monitoring) atomic_store_explicit(&overloads, 0, memory_order_relaxed);
#endif
    probe.enabled = true;
    SDL_UnlockAudioStream(audio.stream);
    SDL_Delay((Uint32)millis);
    SDL_LockAudioStream(audio.stream);
    probe.enabled = false;
    SDL_UnlockAudioStream(audio.stream);
#ifdef __APPLE__
    if (monitoring) {
        AudioObjectRemovePropertyListener(default_device, &property, device_overload, NULL);
        printf("coreaudio_overload_notifications=%u\n", atomic_load_explicit(&overloads, memory_order_relaxed));
    }
#endif
    k_audio_close();

    if (!probe.count || probe.count == MAX_CALLBACKS) return 1;
    if (argc == 5 && !save_samples(argv[4])) return 1;
    qsort(probe.samples, probe.count, sizeof(*probe.samples), compare_ns);
    printf("voices=%d\nsource_rate=%d\nwindow_ms=%d\ncallbacks=%zu\n", voices, source_rate, millis, probe.count);
    printf("render_p95_ns=%" PRIu64 "\nrender_p99_ns=%" PRIu64 "\nrender_max_ns=%" PRIu64 "\n",
           probe.samples[(95 * probe.count + 99) / 100 - 1].elapsed_ns,
           probe.samples[(99 * probe.count + 99) / 100 - 1].elapsed_ns,
           probe.samples[probe.count - 1].elapsed_ns);
    printf("late_callbacks=%zu\nincomplete_callbacks=%zu\nrequested_frames=%" PRIu64
           "\nsubmitted_frames=%" PRIu64 "\n", probe.late, probe.incomplete,
           probe.requested_frames, probe.submitted_frames);
    return probe.late || probe.incomplete ? 1 : 0;
}
