// Wave 36: Complete Deterministic Sandbox (`provide { Env, Rand }` + Child-Thread Inheritance)
import std;
import os;
import testing;

fn read_service_mode(out: u8[>..]&) -> bool needs { Env } {
    return env("K_WAVE36_MODE", out);
}

thread_fn worker_in_sandbox(dummy: i64) {
    let _ = dummy;
    // Worker inherits parent's MemFs, FakeClock, FakeEnv, FakeRng, and CaptureConsole!
    var mv: u8[>..] = [];
    assert(env("K_WAVE36_MODE", mv) && mv[..] == "hermetic");
    assert(clock_ns() == 987654321);
    assert(write_file("worker_note.txt", "from_worker"));
    let r = random_seed();
    assert(r != 0);
    print("worker_print");
    write_stderr("worker_err");
}

fn test_provide_env_and_rand() {
    assert(testing::fake_rng_effective_seed(0) != 0);
    assert(testing::fake_rng_effective_seed(42) == 42);

    // Local FakeEnv CRUD before entering `provide`
    var fenv = testing::FakeEnv { .. };
    assert(!testing::fake_env_set(fenv, "", "bad"));
    assert(testing::fake_env_set(fenv, "K_WAVE36_MODE", "hermetic"));
    assert(testing::fake_env_set(fenv, "TEMP_KEY", "old"));
    assert(testing::fake_env_set(fenv, "TEMP_KEY", "new"));
    assert(testing::fake_env_set(fenv, "DROP_ME", "gone"));
    var v: u8[>..] = [];
    assert(testing::fake_env_get(fenv, "TEMP_KEY", v) && v[..] == "new");
    assert(!testing::fake_env_get(fenv, "MISSING", v));
    assert(testing::fake_env_unset(fenv, "TEMP_KEY"));
    assert(testing::fake_env_unset(fenv, "DROP_ME"));
    assert(!testing::fake_env_unset(fenv, "DROP_ME"));

    // Host env must NOT have K_WAVE36_MODE set
    v.clear();
    assert(!env("K_WAVE36_MODE", v));

    // Deterministic Rand replay across two identical seeds
    var r1 = testing::FakeRng { seed: 20261225 };
    var a1: u64 = 0;
    var b1: u8[8] = [0; 8];
    provide { Rand = &r1 } {
        a1 = random_seed();
        assert(random_bytes(b1[..]));
        assert(testing::fake_rng_state(Rand) != 0);
    }
    assert(testing::fake_rng_state(r1) != 0);

    var r2 = testing::FakeRng { seed: 20261225 };
    var a2: u64 = 0;
    var b2: u8[8] = [0; 8];
    provide { Rand = &r2 } {
        a2 = random_seed();
        assert(random_bytes(b2[..]));
    }
    assert(a1 == a2 && b1[..] == b2[..]);

    // Transparent Env + Console + nested shadowing + child-thread inheritance of Fs/Clock/Env/Rand/Console
    var mem = testing::MemFs { .. };
    var clk = testing::FakeClock { now_ns: 987654321 };
    var rng = testing::FakeRng { seed: 777 };
    var cap = testing::CaptureConsole { .. };

    provide { Fs = mem, Clock = &clk, Env = fenv, Rand = &rng, Console = cap } {
        print("parent_out");
        write_stdout("raw_out;");
        write_stderr("parent_err;");
        v.clear();
        assert(read_service_mode(v) && v[..] == "hermetic");
        assert(setenv("RUNTIME_KEY", "live"));
        v.clear();
        assert(testing::fake_env_get(Env, "RUNTIME_KEY", v) && v[..] == "live");
        assert(testing::fake_env_set(Env, "LIVE2", "v2"));
        assert(testing::fake_env_unset(Env, "LIVE2"));

        // Nested Env shadows outer FakeEnv
        var inner_env = testing::FakeEnv { .. };
        assert(testing::fake_env_set(inner_env, "K_WAVE36_MODE", "shadowed"));
        provide { Env = inner_env } {
            v.clear();
            assert(env("K_WAVE36_MODE", v) && v[..] == "shadowed");
        }
        v.clear();
        assert(env("K_WAVE36_MODE", v) && v[..] == "hermetic");

        // Spawned OS worker thread inherits Fs, Clock, Env, Rand, and Console cleanly!
        let tid = thread_spawn(worker_in_sandbox, 1);
        thread_wait(tid);

        var note: u8[>..] = [];
        assert(read_file("worker_note.txt", note) && note[..] == "from_worker");
    }

    // Console capture collected both parent and child output without leaking to host stdout/stderr
    assert(cap.stdout_buf[..] == "parent_out\nraw_out;worker_print\n");
    assert(cap.stderr_buf[..] == "parent_err;worker_err");

    // Synced back after provide exits; host process env untouched
    v.clear();
    assert(testing::fake_env_get(fenv, "RUNTIME_KEY", v) && v[..] == "live");
    v.clear();
    assert(!env("K_WAVE36_MODE", v));
    v.clear();
    assert(!env("RUNTIME_KEY", v));
}

fn main() {
    test_provide_env_and_rand();
    print("stdlib_wave36_provide_env_rand_threads_test ok");
}
