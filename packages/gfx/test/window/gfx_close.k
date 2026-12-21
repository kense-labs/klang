import gfx;
import std;

fn main() {
    assert(gfx::open_headless(32, 32));
    gfx::defer_close(true);
    assert(gfx::inject_close(false));
    assert(gfx::frame() && gfx::close_requested());
    assert(gfx::frame() && !gfx::close_requested());
    assert(gfx::inject_close(true));
    assert(gfx::frame() && gfx::close_requested());
    gfx::quit();
    assert(!gfx::frame());
    gfx::close();

    // Opt-in belongs to one open device. Reopening restores normal quit.
    assert(gfx::open_headless(32, 32));
    assert(gfx::inject_close(false));
    assert(!gfx::frame());
    gfx::close();
    print("PASS deferred window close, application quit and default close on reopen");
}
