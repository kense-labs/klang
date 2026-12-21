// Adapted for K.
/* A small PCM mixer. The callback never allocates, frees, or enters K.
   SDL's stream lock protects all shared state. PCM copying happens outside
   that lock so loading a sound does not block playback for its duration. */
#include "audio_api.h"
#include <SDL3/SDL.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define AUDIO_SOUNDS K_AUDIO_MAX_SOUNDS
#define AUDIO_VOICES K_AUDIO_MAX_VOICES
enum { AUDIO_BLOCK_FRAMES = 256 };

typedef struct {
    uint64_t id;
    float *samples;
    int64_t frames;
    int rate, channels;
} audio_sound;

typedef struct {
    uint64_t id;
    audio_sound *sound;
    double position;
    float volume, pan, pitch;
    bool loop;
} audio_voice;

static struct {
    bool open, offline;
    int rate;
    SDL_AudioStream *stream;
    audio_sound sounds[AUDIO_SOUNDS];
    audio_voice voices[AUDIO_VOICES];
    char error[1024];
    /* For what the listener hears now: when the last callback ran, how many
       frames it mixed, and the device's buffer, all mixed ahead of the ear. */
    uint64_t mix_ticks;
    int64_t mix_frames;
    int device_frames;
    uint64_t next_id;  /* Never reset: handles stay stale across close/open. */
} audio;

static void audio_lock(void) {
    if (audio.stream) SDL_LockAudioStream(audio.stream);
}
static void audio_unlock(void) {
    if (audio.stream) SDL_UnlockAudioStream(audio.stream);
}
static uint8_t audio_fail(const char *message) {
    snprintf(audio.error, sizeof audio.error, "%s", message);
    return 0;
}
static uint8_t audio_sdl_fail(void) { return audio_fail(SDL_GetError()); }
static bool audio_rate(int64_t rate) { return rate >= 8000 && rate <= 192000; }

static bool audio_params(float volume, float pan, float pitch) {
    // Ordered comparisons reject NaNs and infinities too.
    if (!(volume >= 0 && volume <= 1 && pan >= -1 && pan <= 1 &&
          pitch >= 0.125f && pitch <= 8)) {
        audio_fail("volume must be 0..1, pan -1..1, and pitch 0.125..8 (all finite)");
        return false;
    }
    return true;
}

#ifdef K_COVERAGE_BUILD
static int audio_cov_fi(const char *tag) {
    const char *v = getenv("K_FAULT_INJECT");
    return v && strcmp(v, tag) == 0;
}
#else
#define audio_cov_fi(tag) 0
#endif

static uint64_t audio_id(void) {
    if (audio_cov_fi("pkg.audio.id_exhaust") || audio.next_id == UINT64_MAX) {
        audio_fail("audio handle ids exhausted");
        return 0;
    }
    return ++audio.next_id;
}

static audio_sound *audio_find_sound(k_audio_sound handle) {
    for (int i = 0; handle.id && i < AUDIO_SOUNDS; ++i)
        if (audio.sounds[i].id == handle.id) return &audio.sounds[i];
    audio_fail("a sound that is null, released, or was never created");
    return NULL;
}

static audio_voice *audio_find_voice(k_audio_voice handle) {
    for (int i = 0; handle.id && i < AUDIO_VOICES; ++i)
        if (audio.voices[i].id == handle.id) return &audio.voices[i];
    return NULL;
}

/* Integer-position, unit-rate voices need no interpolation. Mix each span
   up to the sound boundary using contiguous samples and fixed gains. */
static void audio_mix_unit_rate(float *restrict left_mix, float *restrict right_mix,
                                int64_t frames, audio_voice *voice, int64_t position,
                                float left_gain, float right_gain) {
    const audio_sound *sound = voice->sound;
    while (frames > 0) {
        int64_t available = sound->frames - position;
        int64_t count = frames < available ? frames : available;
        const float *restrict input = sound->samples + position * sound->channels;
        if (!right_mix) {
            for (int64_t i = 0; i < count; ++i) left_mix[i] += input[i] * left_gain;
        } else if (sound->channels == 1) {
            for (int64_t i = 0; i < count; ++i) {
                float sample = input[i];
                left_mix[i] += sample * left_gain;
                right_mix[i] += sample * right_gain;
            }
        } else {
            for (int64_t i = 0; i < count; ++i) {
                left_mix[i] += input[i * 2] * left_gain;
                right_mix[i] += input[i * 2 + 1] * right_gain;
            }
        }
        position += count;
        left_mix += count;
        if (right_mix) right_mix += count;
        frames -= count;
        if (position == sound->frames) {
            if (!voice->loop) { voice->id = 0; break; }
            position = 0;
        }
    }
    voice->position = (double)position;
}

/* Called under the stream lock, or synchronously in offline mode. */
static void audio_mix(float *out, int64_t frames) {
    float left_mix[AUDIO_BLOCK_FRAMES], right_storage[AUDIO_BLOCK_FRAMES];
    size_t bytes = (size_t)frames * sizeof(float);
    memset(left_mix, 0, bytes);
    float *right_mix = NULL;
    for (int v = 0; v < AUDIO_VOICES; ++v) {
        audio_voice *voice = &audio.voices[v];
        if (!voice->id) continue;
        audio_sound *sound = voice->sound;
        double step = (double)sound->rate / audio.rate * voice->pitch;
        float left = voice->volume * (voice->pan > 0 ? 1 - voice->pan : 1);
        float right = voice->volume * (voice->pan < 0 ? 1 + voice->pan : 1);
        /* The channels match until a stereo or unequal-gain voice contributes.
           Copy the common prefix once and keep the original voice order. */
        if (!right_mix && (sound->channels != 1 || left != right)) {
            memcpy(right_storage, left_mix, bytes);
            right_mix = right_storage;
        }
        // Leave room for exact double-precision increments through the block.
        if (step == 1.0 && voice->position >= 0 && voice->position < (double)sound->frames &&
            voice->position < (double)(UINT64_C(1) << 52)) {
            int64_t position = (int64_t)voice->position;
            if (voice->position == (double)position) {
                audio_mix_unit_rate(left_mix, right_mix, frames, voice, position, left, right);
                continue;
            }
        }
        for (int64_t f = 0; f < frames; ++f) {
            int64_t a = (int64_t)voice->position;
            int64_t b = a + 1;
            if (b == sound->frames) b = voice->loop ? 0 : a;
            float fraction = (float)(voice->position - a);
            int channels = sound->channels;
            float l0 = sound->samples[a * channels];
            float l1 = sound->samples[b * channels];
            float left_sample = l0 + (l1 - l0) * fraction;
            left_mix[f] += left_sample * left;
            if (right_mix) {
                float right_sample = left_sample;
                if (channels == 2) {
                    float r0 = sound->samples[a * 2 + 1];
                    float r1 = sound->samples[b * 2 + 1];
                    right_sample = r0 + (r1 - r0) * fraction;
                }
                right_mix[f] += right_sample * right;
            }
            voice->position += step;
            if (voice->position >= sound->frames) {
                if (voice->loop) voice->position = fmod(voice->position, (double)sound->frames);
                else { voice->id = 0; break; }
            }
        }
    }
    const float *right_output = right_mix ? right_mix : left_mix;
    for (int64_t i = 0; i < frames; ++i) {
        float left = left_mix[i], right = right_output[i];
        if (left > 1) left = 1;
        if (left < -1) left = -1;
        if (right > 1) right = 1;
        if (right < -1) right = -1;
        out[i * 2] = left;
        out[i * 2 + 1] = right;
    }
}

static void SDLCALL audio_callback(void *userdata, SDL_AudioStream *stream,
                                   int additional, int total) {
    (void)userdata;
    (void)total;
    float block[AUDIO_BLOCK_FRAMES * 2];
    // SDL holds its stream lock. Round up to whole stereo frames.
    int64_t frames = ((int64_t)additional + 7) / 8;
    audio.mix_ticks = SDL_GetTicksNS();
    audio.mix_frames = frames;
    while (frames > 0) {
        int count = frames > AUDIO_BLOCK_FRAMES ? AUDIO_BLOCK_FRAMES : (int)frames;
        audio_mix(block, count);
        if (audio_cov_fi("pkg.audio.put_stream") || !SDL_PutAudioStreamData(stream, block, count * 8)) {
            audio_sdl_fail();
            return;
        }
        frames -= count;
    }
}

uint8_t k_audio_available(void) { return 1; }

uint8_t k_audio_open(int64_t sample_rate, uint8_t offline) {
    audio_lock();
    if (audio.open) {
        audio_fail("audio is already open; close it before opening again");
        audio_unlock();
        return 0;
    }
    audio_unlock();
    if (!audio_rate(sample_rate)) return audio_fail("sample rate must be 8000..192000 Hz");
    audio.rate = (int)sample_rate;
    audio.offline = offline != 0;
    if (offline) { audio.open = true; return 1; }
    if (!SDL_InitSubSystem(SDL_INIT_AUDIO)) return audio_sdl_fail();
    SDL_AudioSpec spec = { SDL_AUDIO_F32, 2, (int)sample_rate };
    audio.stream = audio_cov_fi("pkg.audio.open_stream") ? NULL
                 : SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK,
                                             &spec, audio_callback, NULL);
    if (!audio.stream) {
        audio_sdl_fail();
        SDL_QuitSubSystem(SDL_INIT_AUDIO);
        return 0;
    }
    audio.open = true;
    {
        SDL_AudioSpec device_spec;
        int device_frames = 0;
        if (SDL_GetAudioDeviceFormat(SDL_GetAudioStreamDevice(audio.stream), &device_spec,
                                     &device_frames) && device_frames > 0)
            audio.device_frames = device_frames;
    }
    if (audio_cov_fi("pkg.audio.resume_stream") || !SDL_ResumeAudioStreamDevice(audio.stream)) {
        audio_sdl_fail();
        k_audio_close();
        return 0;
    }
    return 1;
}

void k_audio_close(void) {
    // Destroy waits for the callback and closes the device before samples free.
    if (audio.stream) {
        SDL_DestroyAudioStream(audio.stream);
        audio.stream = NULL;
        SDL_QuitSubSystem(SDL_INIT_AUDIO);
    }
    for (int i = 0; i < AUDIO_SOUNDS; ++i) free(audio.sounds[i].samples);
    memset(audio.sounds, 0, sizeof audio.sounds);
    memset(audio.voices, 0, sizeof audio.voices);
    audio.open = false;
}

int64_t k_audio_error(k_audio_bytes out) {
    audio_lock();
    int64_t n = (int64_t)strlen(audio.error);
    int64_t count = n < out.len ? n : out.len;
    if (out.data && count > 0) memcpy(out.data, audio.error, (size_t)count);
    audio_unlock();
    return n;
}

k_audio_sound k_audio_create_sound(k_audio_f32_slice samples, int64_t sample_rate,
                                     int64_t channels) {
    k_audio_sound result = { 0 };
    audio_lock();
    if (!audio.open) audio_fail("audio is not open");
    else if (!audio_rate(sample_rate)) audio_fail("sample rate must be 8000..192000 Hz");
    else if (channels != 1 && channels != 2) audio_fail("a sound must have one or two channels");
    else if (!samples.data || samples.len <= 0 || samples.len % channels ||
             (uint64_t)samples.len > SIZE_MAX / sizeof(float))
        audio_fail("PCM must contain nonempty complete frames of mono or stereo samples");
    else {
        audio_sound *slot = NULL;
        for (int i = 0; i < AUDIO_SOUNDS; ++i)
            if (!audio.sounds[i].id) { slot = &audio.sounds[i]; break; }
        if (!slot) audio_fail("all 256 sound slots are in use");
        else {
            // Only the main thread adds sounds; this slot stays free unlocked.
            audio_unlock();
            // K slices can originate in packed records. Copy before reading
            // float values so validation never assumes source alignment.
            float *copy = audio_cov_fi("pkg.audio.pcm_oom") ? NULL
                        : (float *)malloc((size_t)samples.len * sizeof(float));
            if (!copy) {
                audio_lock();
                audio_fail("out of memory copying PCM samples");
                audio_unlock();
                return result;
            }
            memcpy(copy, samples.data, (size_t)samples.len * sizeof(float));
            for (int64_t i = 0; i < samples.len; ++i) {
                if (!(copy[i] >= -1 && copy[i] <= 1)) {
                    free(copy);
                    audio_lock();
                    audio_fail("PCM samples must be finite and within [-1, 1]");
                    audio_unlock();
                    return result;
                }
            }
            audio_lock();
            result.id = audio_id();
            if (result.id)
                *slot = (audio_sound){ result.id, copy, samples.len / channels,
                                       (int)sample_rate, (int)channels };
            else free(copy);
        }
    }
    audio_unlock();
    return result;
}

uint8_t k_audio_release_sound(k_audio_sound sound) {
    if (!sound.id) return 1;
    audio_lock();
    audio_sound *slot = audio_find_sound(sound);
    float *samples = NULL;
    if (slot) {
        for (int i = 0; i < AUDIO_VOICES; ++i)
            if (audio.voices[i].sound == slot) audio.voices[i].id = 0;
        samples = slot->samples;
        memset(slot, 0, sizeof *slot);
    }
    audio_unlock();
    free(samples);
    return slot != NULL;
}

k_audio_voice k_audio_play(k_audio_sound sound, float volume, float pan,
                             float pitch, uint8_t loop) {
    k_audio_voice result = { 0 };
    audio_lock();
    audio_sound *source = audio_find_sound(sound);
    if (source && audio_params(volume, pan, pitch)) {
        audio_voice *slot = NULL;
        for (int i = 0; i < AUDIO_VOICES; ++i)
            if (!audio.voices[i].id) { slot = &audio.voices[i]; break; }
        if (!slot) audio_fail("all 64 voice slots are playing");
        else {
            result.id = audio_id();
            if (result.id)
                *slot = (audio_voice){ result.id, source, 0, volume, pan, pitch, loop != 0 };
        }
    }
    audio_unlock();
    return result;
}

uint8_t k_audio_playing(k_audio_voice voice) {
    audio_lock();
    bool playing = audio_find_voice(voice) != NULL;
    audio_unlock();
    return playing;
}

void k_audio_stop(k_audio_voice voice) {
    audio_lock();
    audio_voice *slot = audio_find_voice(voice);
    if (slot) slot->id = 0;
    audio_unlock();
}

void k_audio_stop_all(void) {
    audio_lock();
    memset(audio.voices, 0, sizeof audio.voices);
    audio_unlock();
}

uint8_t k_audio_set_voice(k_audio_voice voice, float volume, float pan, float pitch) {
    audio_lock();
    audio_voice *slot = audio_find_voice(voice);
    bool ok = false;
    if (!slot) audio_fail("voice is no longer playing");
    else if (audio_params(volume, pan, pitch)) {
        slot->volume = volume;
        slot->pan = pan;
        slot->pitch = pitch;
        ok = true;
    }
    audio_unlock();
    return ok;
}

/* Where the listener is in the voice's sound, in seconds: the mixer's place
   less what is mixed but not yet heard (queued in the stream, and the
   device's buffer), plus the time since the last callback, at most what it
   mixed. -1 for a voice that is not playing. */
double k_audio_voice_position(k_audio_voice voice) {
    audio_lock();
    audio_voice *slot = audio_find_voice(voice);
    double seconds = -1;
    if (slot) {
        audio_sound *sound = slot->sound;
        double step = (double)sound->rate / audio.rate * slot->pitch;
        double frames = slot->position;
        if (audio.stream) {
            double ahead = SDL_GetAudioStreamQueued(audio.stream) / 8.0 + audio.device_frames;
            double since = (double)(SDL_GetTicksNS() - audio.mix_ticks) * 1e-9 * audio.rate;
            if (since > (double)audio.mix_frames) since = (double)audio.mix_frames;
            if (audio.mix_ticks == 0) since = 0;
            frames -= (ahead - since) * step;
            if (frames < 0) frames = slot->loop ? frames + (double)sound->frames : 0;
        }
        seconds = frames / sound->rate;
    }
    audio_unlock();
    return seconds;
}

/* Move a playing voice to that many seconds into its sound. */
uint8_t k_audio_seek(k_audio_voice voice, double seconds) {
    audio_lock();
    audio_voice *slot = audio_find_voice(voice);
    bool ok = false;
    if (!slot) audio_fail("voice is no longer playing");
    else if (!(seconds >= 0)) audio_fail("seek needs a position of 0 or more seconds");
    else {
        double frames = seconds * slot->sound->rate;
        if (frames >= (double)slot->sound->frames)
            frames = slot->loop ? fmod(frames, (double)slot->sound->frames)
                                : (double)slot->sound->frames - 1;
        slot->position = frames;
        ok = true;
    }
    audio_unlock();
    return ok;
}

uint8_t k_audio_render(k_audio_f32_slice out) {
    audio_lock();
    bool ok = false;
    if (!audio.open || !audio.offline) audio_fail("render requires an offline mixer");
    else if (out.len < 0 || out.len % 2 || (out.len && !out.data) ||
             (uint64_t)out.len > SIZE_MAX / sizeof(float))
        audio_fail("render requires complete stereo frames");
    else {
        // Output slices can also be unaligned (a packed K struct field).
        // Mix into aligned blocks, then copy their object representation.
        float block[AUDIO_BLOCK_FRAMES * 2];
        uint8_t *destination = (uint8_t *)out.data;
        int64_t remaining = out.len / 2;
        while (remaining) {
            int count = remaining > AUDIO_BLOCK_FRAMES ? AUDIO_BLOCK_FRAMES : (int)remaining;
            audio_mix(block, count);
            memcpy(destination, block, (size_t)count * 2 * sizeof(float));
            destination += count * 2 * sizeof(float);
            remaining -= count;
        }
        ok = true;
    }
    audio_unlock();
    return ok;
}
