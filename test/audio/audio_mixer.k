// The real playback mixer, advanced by exact frame counts without a device.
import audio;

fn expect(out: const f32[:], expected: const f32[:]) {
    assert(out == expected);
}

fn main() {
    assert(audio::available());
    assert(audio::open_offline(48000));
    var pcm: f32[>..] = [0.0, 0.5, 1.0, -1.0];
    let sound = audio::create_sound(pcm);
    assert(sound.id != 0);
    pcm[0] = 0.75; // Mutating the original must not change the copied sound.
    pcm.resize(0);  // Native playback owns a copy, not this K allocation.
    let voice = audio::play(sound);
    var out: f32[8] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    assert(audio::render(out));
    expect(out, [0.0, 0.0, 0.5, 0.5, 1.0, 1.0, -1.0, -1.0]);
    assert(!audio::playing(voice));
    assert(audio::render(out));
    expect(out, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
    print("mono copied, completed, silence");

    // Half-speed linear interpolation; changing parameters does not restart.
    let slow = audio::play(sound, 0.5, -1.0, 0.5);
    assert(audio::render(out));
    expect(out, [0.0, 0.0, 0.125, 0.0, 0.25, 0.0, 0.375, 0.0]);
    assert(audio::set_voice(slow, 1.0, 1.0, 1.0));
    assert(audio::render(out));
    expect(out, [0.0, 1.0, 0.0, -1.0, 0.0, 0.0, 0.0, 0.0]);
    print("gain, pan, interpolation, live update");

    let stereo = audio::create_sound([0.5, -0.5, 1.0, -1.0], 24000, 2);
    let looping = audio::play(stereo, 1.0, 0.0, 1.0, true);
    assert(audio::render(out));
    expect(out, [0.5, -0.5, 0.75, -0.75, 1.0, -1.0, 0.75, -0.75]);
    assert(audio::playing(looping));
    audio::stop(looping);
    assert(!audio::playing(looping));
    print("stereo, sample rates, loop boundary, stop");

    // Unit-rate stereo with an odd-length loop and unequal gains on each ear.
    let unit_sound = audio::create_sound([0.25, -0.75, 0.5, 1.0, -0.5, 0.25], 48000, 2);
    let unit_loop = audio::play(unit_sound, 0.5, 0.5, 1.0, true);
    assert(audio::render(out));
    expect(out, [0.0625, -0.375, 0.125, 0.5, -0.125, 0.125, 0.0625, -0.375]);
    audio::stop(unit_loop);

    // A fractional seek still needs interpolation at unit playback rate.
    let fractional = audio::play(unit_sound, 1.0, 0.0, 1.0, true);
    assert(audio::seek(fractional, 0.5 / 48000.0));
    assert(audio::render(out));
    expect(out, [0.375, 0.125, 0.0, 0.625, -0.125, -0.25, 0.375, 0.125]);
    audio::stop(fractional);
    assert(audio::release_sound(unit_sound));

    // Check every stereo sample across irregular loop and render boundaries.
    var pattern: f32[>..] = [];
    for i in 0..47 {
        pattern.push(((i % 13) - 6) * 0.125);
        pattern.push(((i % 7) - 3) * 0.25);
    }
    let patterned_sound = audio::create_sound(pattern, 48000, 2);
    let patterned_voice = audio::play(patterned_sound, 0.75, -0.5, 1.0, true);
    var patterned_out: f32[>..] = [];
    patterned_out.resize(1046, 0.0);
    assert(audio::render(patterned_out));
    for i in 0..523 {
        let from = (i % 47) * 2;
        assert(patterned_out[i * 2] == pattern[from] * 0.75);
        assert(patterned_out[i * 2 + 1] == pattern[from + 1] * 0.375);
    }
    audio::stop(patterned_voice);
    assert(audio::release_sound(patterned_sound));

    // A stereo one-shot splits the accumulated mono signal. The subsequent
    // mono voice must reach both channels, including when the stereo voice ends.
    let center = audio::create_sound([0.25, -0.25, 0.5, -0.5, 0.125]);
    let sides = audio::create_sound([0.5, -0.25, -0.5, 0.125], 48000, 2);
    let early = audio::play(center, 0.5, 0.0, 1.0, true);
    let split = audio::play(sides, 0.5);
    let late = audio::play(center, 0.25, 0.0, 1.0, true);
    assert(early.id != 0 && split.id != 0 && late.id != 0);
    assert(audio::render(out));
    expect(out, [0.4375, 0.0625, -0.4375, -0.125, 0.375, 0.375, -0.375, -0.375]);
    assert(!audio::playing(split));
    assert(audio::render(out));
    expect(out, [0.09375, 0.09375, 0.1875, 0.1875, -0.1875, -0.1875, 0.375, 0.375]);
    assert(audio::release_sound(center));
    assert(audio::release_sound(sides));

    let loud = audio::create_sound([0.75, -0.75]);
    let first = audio::play(loud);
    let second = audio::play(loud);
    assert(first.id != second.id);
    assert(audio::render(out));
    expect(out, [1.0, 1.0, -1.0, -1.0, 0.0, 0.0, 0.0, 0.0]);
    let retained = audio::play(loud, 1.0, 0.0, 1.0, true);
    assert(audio::release_sound(loud));
    assert(!audio::playing(retained));
    assert(!audio::release_sound(loud));
    assert(audio::play(loud).id == 0);
    audio::stop(retained);
    print("overlap, clipping, release stops voices, stale handles");

    let old = audio::play(sound, 1.0, 0.0, 1.0, true);
    audio::close();
    audio::close();
    assert(!audio::playing(old));
    assert(audio::open_offline());
    let fresh = audio::create_sound([1.0]);
    assert(fresh.id != sound.id);
    assert(audio::play(sound).id == 0);
    let fresh_voice = audio::play(fresh, 1.0, 0.0, 1.0, true);
    audio::stop(old);
    assert(audio::playing(fresh_voice));
    var long_output: f32[>..] = [];
    long_output.resize(1200, 0.0);
    assert(audio::render(long_output)); // Cross multiple native block boundaries.
    for sample in long_output { assert(sample == 1.0); }
    audio::stop_all();
    assert(!audio::playing(fresh_voice));
    audio::close();
    print("close/open invalidates handles, stop all");
}
