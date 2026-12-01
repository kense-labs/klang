// Unit tests for Cordis gateway_net, application host, inference host, and memory budget.
#include "application.h"
#include "content_digest.h"
#include "gateway_net.h"
#include "graph.h"
#include "guest_call.h"
#include "memory_budget.h"
#include "runtime/runtime_tasks.h"
#include "shared_library.h"
#include "tcp_read.h"
#include "tcp_socket.h"
#include "tcp_stream.h"
#include "typescript_project.h"

#include <chrono>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

#ifdef _MSC_VER
#include <crtdbg.h>
#endif
#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <cstdlib>
#else
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#endif

namespace fs = std::filesystem;
namespace cordis_tcp = klang::cordis::tcp;
using namespace std::chrono_literals;

static void Require(bool ok, const std::string &msg) {
    if (!ok) throw std::runtime_error(msg);
}

static void SetEnvVar(const char *k, const char *v) {
#ifdef _WIN32
    _putenv_s(k, v ? v : "");
    SetEnvironmentVariableA(k, v && *v ? v : nullptr);
#else
    if (v) setenv(k, v, 1);
    else unsetenv(k);
#endif
}

static void UnsetEnvVar(const char *k) {
#ifdef _WIN32
    _putenv_s(k, "");
    SetEnvironmentVariableA(k, nullptr);
#else
    unsetenv(k);
#endif
}

static void CloseSock(cordis_tcp::Socket fd) {
    cordis_tcp::Close(fd);
}

static int RecvExact(cordis_tcp::Socket fd, void *buf, size_t n) {
    size_t got = 0;
    while (got < n) {
        int r = static_cast<int>(recv(fd, static_cast<char *>(buf) + got, static_cast<int>(n - got), 0));
        if (r <= 0) return -1;
        got += static_cast<size_t>(r);
    }
    return static_cast<int>(got);
}

static k_cordis_app_text TextOf(const std::string &s) {
    return { reinterpret_cast<const uint8_t *>(s.data()), (int64_t)s.size() };
}

static std::string LastErr() {
    auto n = k_cordis_app_error_v1({ nullptr, 0 });
    if (n <= 0) return {};
    std::string out((size_t)n, '\0');
    k_cordis_app_error_v1({ reinterpret_cast<uint8_t *>(out.data()), n });
    return out;
}

static void WriteText(const fs::path &p, const std::string &s) {
    std::ofstream f(p, std::ios::binary | std::ios::trunc);
    f.write(s.data(), (std::streamsize)s.size());
    Require(f.good(), "write failed: " + p.string());
}

static cordis_tcp::Socket ConnectLoopback(uint32_t port) {
    cordis_tcp::Socket fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    Require(fd != cordis_tcp::invalid_socket, "socket");
    sockaddr_in addr {};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = htons((uint16_t)port);
    Require(connect(fd, reinterpret_cast<sockaddr *>(&addr), sizeof addr) == 0, "connect");
    return fd;
}

static void MakeSocketPair(cordis_tcp::Socket out[2]) {
#ifdef _WIN32
    cordis_tcp::Socket ls = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    Require(ls != cordis_tcp::invalid_socket, "pair listen socket");
    sockaddr_in addr {};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = 0;
    Require(bind(ls, reinterpret_cast<sockaddr *>(&addr), sizeof addr) == 0, "pair bind");
    Require(listen(ls, 1) == 0, "pair listen");
    int alen = sizeof addr;
    Require(getsockname(ls, reinterpret_cast<sockaddr *>(&addr), &alen) == 0, "pair getsockname");
    cordis_tcp::Socket c = ConnectLoopback(ntohs(addr.sin_port));
    cordis_tcp::Socket s = accept(ls, nullptr, nullptr);
    CloseSock(ls);
    Require(s != cordis_tcp::invalid_socket, "pair accept");
    out[0] = s;
    out[1] = c;
#else
    Require(socketpair(AF_UNIX, SOCK_STREAM, 0, out) == 0, "socketpair");
#endif
}

static void TestGatewayNet() {
    // Invalid listen parameters & null-handle safety
    Require(k_gateway_listen_v1(70000, 1, 1000).token == 0, "port > 65535");
    Require(k_gateway_listen_v1(0, 0, 1000).token == 0, "capacity == 0");
    Require(k_gateway_listen_v1(0, 2000, 1000).token == 0, "capacity > 1024");
    Require(k_gateway_listen_v1(0, 1, 0).token == 0, "budget == 0");
    Require(k_gateway_port_v1({ 0 }) == 0, "null port");
    Require(k_gateway_accept_v1({ 0 }).token == 0, "null accept");
    Require(k_gateway_peak_pending_v1({ 0 }) == 0, "null peak");
    Require(k_gateway_connected_v1({ 0 }) == 0, "null connected");
    Require(k_gateway_peer_status_v1({ 0 }) == K_GATEWAY_CLOSED, "null peer_status");
    Require(k_gateway_read_v1({ 0 }, { nullptr, 0 }) == K_GATEWAY_CLOSED, "null read");
    Require(k_gateway_write_v1({ 0 }, { nullptr, 0 }) == K_GATEWAY_CLOSED, "null write");
    k_gateway_finish_v1({ 0 }, K_GATEWAY_DONE);
    k_gateway_close_connection_v1({ 0 });
    k_gateway_close_listener_v1({ 0 });

    // 1. Normal loopback request/response + peer_status + finish + peak_pending
    auto listener = k_gateway_listen_v1(0, 2, 2000);
    Require(listener.token != 0, "listen ok");
    uint32_t port = k_gateway_port_v1(listener);
    Require(port > 0, "ephemeral port > 0");

    auto cfd = ConnectLoopback(port);
    auto conn = k_gateway_accept_v1(listener);
    Require(k_gateway_connected_v1(conn) == 1, "accepted connected");
    Require(k_gateway_peak_pending_v1(listener) >= 1, "peak_pending >= 1");

    // Idle peer -> K_GATEWAY_OK
    Require(k_gateway_peer_status_v1(conn) == K_GATEWAY_OK, "idle peer OK");

    // Send 4 bytes from client -> peer_status sees extra byte (K_GATEWAY_BAD_REQUEST)
    const char req[] = "PING";
    Require(send(cfd, req, 4, 0) == 4, "client send");
    std::this_thread::sleep_for(20ms);
    Require(k_gateway_peer_status_v1(conn) == K_GATEWAY_BAD_REQUEST, "unread peer byte");

    // Read 4 bytes & invalid negative length
    uint8_t buf[8] {};
    Require(k_gateway_read_v1(conn, { buf, -1 }) == K_GATEWAY_CLOSED, "negative read len");
    Require(k_gateway_read_v1(conn, { buf, 4 }) == K_GATEWAY_OK, "read 4 ok");
    Require(std::memcmp(buf, "PING", 4) == 0, "read payload matches");

    // Write 4 bytes back + finish(DONE) + invalid finish status
    const uint8_t rep[] = "PONG";
    Require(k_gateway_write_v1(conn, { rep, 4 }) == K_GATEWAY_OK, "write 4 ok");
    k_gateway_finish_v1(conn, 0);    // invalid status ignored
    k_gateway_finish_v1(conn, 99);   // invalid status ignored
    k_gateway_finish_v1(conn, K_GATEWAY_DONE);
    char cbuf[9] {};
    Require(RecvExact(cfd, cbuf, 9) == 9, "client recv");
    Require(std::memcmp(cbuf, "PONG", 4) == 0 && (uint8_t)cbuf[4] == K_GATEWAY_DONE, "reply + DONE frame");

    // Close client -> peer_status sees K_GATEWAY_CLOSED, read sees K_GATEWAY_CLOSED
    CloseSock(cfd);
    std::this_thread::sleep_for(20ms);
    Require(k_gateway_peer_status_v1(conn) == K_GATEWAY_CLOSED, "peer closed");
    Require(k_gateway_read_v1(conn, { buf, 4 }) == K_GATEWAY_CLOSED, "read on closed");
    k_gateway_close_connection_v1(conn);

    // 2. Partial read then EOF -> K_GATEWAY_BAD_REQUEST (tests Poll + partial offset)
    auto cfd2 = ConnectLoopback(port);
    auto conn2 = k_gateway_accept_v1(listener);
    Require(k_gateway_connected_v1(conn2) == 1, "conn2 accepted");
    std::thread sender([cfd2] {
        std::this_thread::sleep_for(25ms);
        const char part[] = "AB";
        send(cfd2, part, 2, 0);
        std::this_thread::sleep_for(20ms);
        CloseSock(cfd2);
    });
    Require(k_gateway_read_v1(conn2, { buf, 4 }) == K_GATEWAY_BAD_REQUEST, "partial read EOF -> BAD_REQUEST");
    sender.join();
    k_gateway_close_connection_v1(conn2);
    k_gateway_close_listener_v1(listener);

    // 3. Capacity saturation (K_GATEWAY_BUSY) & pending queue expiry (K_GATEWAY_DEADLINE)
    auto small_l = k_gateway_listen_v1(0, 1, 500);
    Require(small_l.token != 0, "small listener");
    uint32_t sport = k_gateway_port_v1(small_l);
    auto held = ConnectLoopback(sport);
    // Wait briefly so acceptor enqueues `held` (filling capacity=1)
    std::this_thread::sleep_for(50ms);
    auto rejected = ConnectLoopback(sport);
    uint8_t frame[5] {};
    auto rn = RecvExact(rejected, frame, 5);
    Require(rn == 5 && frame[0] == K_GATEWAY_BUSY, "capacity=1 sends K_GATEWAY_BUSY");
    CloseSock(rejected);

    // Wait for `held` to expire in the pending queue -> receives K_GATEWAY_DEADLINE
    auto en = RecvExact(held, frame, 5);
    Require(en == 5 && frame[0] == K_GATEWAY_DEADLINE, "pending expiry sends K_GATEWAY_DEADLINE");
    CloseSock(held);

    // 4. Accepted connection deadline expiry (peer_status, read, finish(DONE) falling back to DEADLINE, and bind-in-use)
    Require(k_gateway_listen_v1(sport, 1, 100).token == 0, "bind on already-used port fails");
    auto slow = ConnectLoopback(sport);
    auto sconn = k_gateway_accept_v1(small_l);
    Require(k_gateway_connected_v1(sconn) == 1, "sconn accepted");
    std::this_thread::sleep_for(600ms);
    Require(k_gateway_peer_status_v1(sconn) == K_GATEWAY_DEADLINE, "expired peer_status");
    Require(k_gateway_read_v1(sconn, { buf, 4 }) == K_GATEWAY_DEADLINE, "expired read");
    k_gateway_finish_v1(sconn, K_GATEWAY_DONE); // expired DONE triggers Transfer==DEADLINE -> SendControl(DEADLINE)
    auto dn = RecvExact(slow, frame, 5);
    Require(dn == 5 && frame[0] == K_GATEWAY_DEADLINE, "expired finish DONE sends DEADLINE frame");
    CloseSock(slow);
    k_gateway_close_connection_v1(sconn);

    // 4b. Write to closed peer -> EPIPE/ECONNRESET (!WouldBlock -> K_GATEWAY_CLOSED) and full send buffer -> deadline
    auto writer_cli = ConnectLoopback(sport);
    int rcvbuf = 4096;
    setsockopt(writer_cli, SOL_SOCKET, SO_RCVBUF, reinterpret_cast<const char *>(&rcvbuf), sizeof rcvbuf);
    auto wconn = k_gateway_accept_v1(small_l);
    Require(k_gateway_connected_v1(wconn) == 1, "wconn accepted");
    // Saturate send buffer without client reading so Transfer hits POLLOUT + deadline -> K_GATEWAY_CLOSED (offset > 0)
    std::vector<uint8_t> big(4 * 1024 * 1024, 0x55);
    int32_t wr = K_GATEWAY_OK;
    for (int attempt = 0; attempt < 8 && wr == K_GATEWAY_OK; ++attempt)
        wr = k_gateway_write_v1(wconn, { big.data(), (int64_t)big.size() });
    Require(wr == K_GATEWAY_CLOSED || wr == K_GATEWAY_DEADLINE, "stalled big write times out");
    CloseSock(writer_cli);
    k_gateway_close_connection_v1(wconn);

    // 4c. Write after client resets socket -> !WouldBlock returns K_GATEWAY_CLOSED
    auto wlist = k_gateway_listen_v1(0, 2, 1000);
    auto rcli = ConnectLoopback(k_gateway_port_v1(wlist));
    auto rconn = k_gateway_accept_v1(wlist);
    struct linger lg { 1, 0 };
    setsockopt(rcli, SOL_SOCKET, SO_LINGER, reinterpret_cast<const char *>(&lg), sizeof lg);
    CloseSock(rcli);
    std::this_thread::sleep_for(20ms);
    uint8_t tiny[4] { 1, 2, 3, 4 };
    int32_t rst_res = K_GATEWAY_OK;
    for (int i = 0; i < 4 && rst_res == K_GATEWAY_OK; ++i)
        rst_res = k_gateway_write_v1(rconn, { tiny, 4 });
    Require(rst_res == K_GATEWAY_CLOSED, "write on RST socket returns CLOSED");
    k_gateway_close_connection_v1(rconn);
    k_gateway_close_listener_v1(wlist);

    // 5. Closing listener unblocks waiting accept returning token 0
    std::thread stopper([small_l] {
        std::this_thread::sleep_for(40ms);
        k_gateway_close_listener_v1(small_l);
    });
    auto closed_conn = k_gateway_accept_v1(small_l);
    stopper.join();
    Require(closed_conn.token == 0, "accept on closed listener returns 0");

    // 6. Fault-injection recovery tests for transient/fatal poll & accept errors
#ifdef K_COVERAGE_BUILD
    {
        struct ScopedFault {
            explicit ScopedFault(const char *tag) { SetEnvVar("K_TEST_FAULT_INJECT", tag); }
            ~ScopedFault() { UnsetEnvVar("K_TEST_FAULT_INJECT"); }
        };
        {
            ScopedFault f("cordis.gateway.poll_eintr:1,cordis.gateway.accept_retry:1");
            auto gl = k_gateway_listen_v1(0, 2, 1000);
            Require(gl.token != 0, "listen for retry test");
            auto gc = ConnectLoopback(k_gateway_port_v1(gl));
            auto gconn = k_gateway_accept_v1(gl);
            Require(k_gateway_connected_v1(gconn) == 1, "acceptor recovered from EINTR and ECONNABORTED");
            CloseSock(gc);
            k_gateway_close_connection_v1(gconn);
            k_gateway_close_listener_v1(gl);
        }
        {
            ScopedFault f("cordis.gateway.poll_err:1");
            auto gl = k_gateway_listen_v1(0, 2, 1000);
            Require(gl.token != 0, "listen for poll_err");
            auto gconn = k_gateway_accept_v1(gl);
            Require(gconn.token == 0, "fatal poll error stops acceptor cleanly");
            k_gateway_close_listener_v1(gl);
        }
        {
            ScopedFault f("cordis.gateway.accept_err:1");
            auto gl = k_gateway_listen_v1(0, 2, 1000);
            Require(gl.token != 0, "listen for accept_err");
            auto gc = ConnectLoopback(k_gateway_port_v1(gl));
            auto gconn = k_gateway_accept_v1(gl);
            Require(gconn.token == 0, "fatal accept error stops acceptor cleanly");
            CloseSock(gc);
            k_gateway_close_listener_v1(gl);
        }
    }
#endif
}

static void TestApplicationHost(const fs::path &tmp, const std::string &mock_inf_path,
                                const std::string &diag_prov_path) {
    // Null handles, empty/NUL args, memory budget
    Require(k_cordis_app_open_v1({ nullptr, 0 }, { nullptr, 0 }).token == 0, "empty manifest");
    Require(LastErr().find("invalid_argument") != std::string::npos, "invalid_argument err");
    std::string with_nul("a\0b", 3);
    Require(k_cordis_app_open_v1(TextOf(with_nul), TextOf("x")).token == 0, "NUL manifest");
    Require(LastErr().find("unexpected NUL") != std::string::npos, "NUL err");
    Require(k_cordis_app_select_v1({ 0 }, TextOf("a"), TextOf("l")) == -1, "select null app");
    Require(k_cordis_app_ready_v1({ 0 }) == 0, "ready null");
    Require(k_cordis_app_graph_v1({ 0 }, { nullptr, 0 }) == 0, "graph null");
    Require(k_cordis_app_provider_v1({ 0 }, { nullptr, 0 }) == 0, "provider null");
    Require(k_cordis_app_reader_provider_v1({ 0 }, { nullptr, 0 }) == 0, "reader provider null");
    Require(k_cordis_app_adopt_v1({ 0 }, { 0 }, 4).token == 0, "adopt null");
    Require(k_cordis_app_pump_v1({ 0 }).token == 0, "pump null");
    Require(k_cordis_app_take_v1({ 0 }, { nullptr, 0 }).status == K_TCP_STREAM_ERROR, "take null");
    auto st0 = k_cordis_app_stats_v1({ 0 });
    Require(st0.submitted_reads == 0, "stats null");
    Require(k_cordis_app_inference_layout_v1({ 0 }).input.elements == 0, "layout null");
    Require(k_cordis_app_inference_workspace_v1({ 0 }).active_measured == 0, "workspace null");
    Require(k_cordis_app_infer_v1({ 0 }, { nullptr, 0 }).token == 0, "infer null app");
    Require(k_cordis_app_inference_task_v1({ 0 }).token == 0, "infer task null");
    Require(k_cordis_app_task_ready_v1({ 0 }) == 0, "task ready null");
    Require(k_cordis_app_inference_output_v1({ 0 }, { nullptr, 0 }) == 0, "infer output null");
    k_cordis_app_discard_task_v1({ 0 });
    k_cordis_app_discard_inference_task_v1({ 0 });

    // Memory budget: 0 bytes -> invalid_argument; positive on macOS -> memory_budget_unavailable
    Require(k_cordis_app_require_memory_budget_v1(0) == 0, "budget 0 fails");
    Require(LastErr().find("invalid_argument") != std::string::npos, "budget 0 err");
#ifndef __linux__
    Require(k_cordis_app_require_memory_budget_v1(1024 * 1024) == 0, "macOS cgroup unavailable");
    Require(LastErr().find("memory_budget_unavailable") != std::string::npos, "budget unavailable err");
#else
    // On Linux, exercise real ProcessMemoryBoundary() and synthetic cgroup v2 parsing paths
    // (octal escapes, traversal rejection, memory.max/swap.max walk, private namespace fallback).
    (void)k_cordis_app_require_memory_budget_v1(1);
    auto cg_root = tmp / "cg mount";
    auto cg_leaf = cg_root / "sub";
    fs::create_directories(cg_leaf);
    WriteText(cg_root / "memory.max", "max\n");
    WriteText(cg_leaf / "memory.max", "1048576\n");
    WriteText(cg_leaf / "memory.swap.max", "0\n");
    WriteText(cg_leaf / "cgroup.procs", std::to_string((long long)getpid()) + "\n");
    auto cg_file = tmp / "cg_self";
    auto mi_file = tmp / "cg_mountinfo";
    WriteText(cg_file, "1:name=systemd:/x\n0::/sub\n");
    std::string esc_mount = cg_root.string();
    for (size_t pos = 0; (pos = esc_mount.find(' ', pos)) != std::string::npos; pos += 4)
        esc_mount.replace(pos, 1, "\\040");
    WriteText(mi_file,
              "10 1 0:1 / /proc rw - proc proc rw\n"
              "11 1 0:2 rel /bad rw - cgroup2 cgroup2 rw\n"
              "12 1 0:3 / " + esc_mount + " rw - cgroup2 cgroup2 rw\n"
              "13 1 0:4 /other " + esc_mount + " rw - cgroup2 cgroup2 rw\n");
    auto mb = klang::cordis::ReadMemoryBoundary(cg_file.c_str(), mi_file.c_str(), false);
    Require(mb.group_visible && mb.memory_max && *mb.memory_max == 1048576 && mb.swap_disabled,
            "synthetic cgroup v2 bounds");
    // Require real cgroup2 magic rejects tmpfs directory
    auto mb_strict = klang::cordis::ReadMemoryBoundary(cg_file.c_str(), mi_file.c_str(), true);
    Require(!mb_strict.group_visible, "strict cgroup2 magic rejects non-cgroup2 dir");
    // Non-member cgroup.procs returns false (memory_budget.cpp:47)
    WriteText(cg_leaf / "cgroup.procs", "99999999\n");
    Require(!klang::cordis::ReadMemoryBoundary(cg_file.c_str(), mi_file.c_str(), false).group_visible,
            "reject non-member cgroup.procs");
    // Reject traversal and non-v2 cgroup files
    WriteText(cg_file, "0::/../escape\n");
    Require(!klang::cordis::ReadMemoryBoundary(cg_file.c_str(), mi_file.c_str(), false).group_visible,
            "reject traversal in cgroup");
    WriteText(cg_file, "1:cpu:/only_v1\n");
    Require(!klang::cordis::ReadMemoryBoundary(cg_file.c_str(), mi_file.c_str(), false).group_visible,
            "reject missing v2 cgroup");
#endif

    // Stage two distinct copies of mock inference provider + model + runtime dummy files
    auto dir = tmp / "inf_app";
    fs::create_directories(dir);
    auto prov1 = dir / "inf_v1.dylib";
    auto prov2 = dir / "inf_v2.dylib";
    fs::copy_file(mock_inf_path, prov1, fs::copy_options::overwrite_existing);
    fs::copy_file(mock_inf_path, prov2, fs::copy_options::overwrite_existing);
    auto rt_file = dir / "mock_rt.bin";
    auto model_ok = dir / "model.onnx";
    auto model_empty = dir / "empty.onnx";
    auto model_fail = dir / "fail.onnx";
    WriteText(rt_file, "FAKE_RT_BYTES");
    WriteText(model_ok, "GOOD_MODEL");
    WriteText(model_empty, "");
    WriteText(model_fail, "FAIL_MODEL");

    // 1. Missing inputs error
    auto m_noinp = dir / "m_noinp.json";
    WriteText(m_noinp, R"({"version":2,"selections":{"inference":"v1"},"providers":{"v1":{"service":"inference","version":1,"library":"inf_v1.dylib"}}})");
    auto lock_noinp = dir / "m_noinp.lock";
    WriteText(lock_noinp, klang::cordis::Catalog::Load(m_noinp.string(), {}).Resolve("inference").Document());
    Require(k_cordis_app_open_inference_v1(TextOf(m_noinp.string()), TextOf(lock_noinp.string())).token == 0,
            "missing model/runtime inputs fails");
    Require(LastErr().find("inference_inputs") != std::string::npos, "inference_inputs err: " + LastErr());

    // 2. Empty model error
    auto m_empty = dir / "m_empty.json";
    WriteText(m_empty, R"({"version":2,"selections":{"inference":"v1"},"providers":{"v1":{"service":"inference","version":1,"library":"inf_v1.dylib","inputs":{"model":"empty.onnx","runtime":"mock_rt.bin"}}}})");
    auto lock_empty = dir / "m_empty.lock";
    WriteText(lock_empty, klang::cordis::Catalog::Load(m_empty.string(), {}).Resolve("inference").Document());
    Require(k_cordis_app_open_inference_v1(TextOf(m_empty.string()), TextOf(lock_empty.string())).token == 0,
            "empty model fails");
    Require(LastErr().find("inference_model_size") != std::string::npos, "empty model err: " + LastErr());

    // 3. Model rejected by init_model -> inference_model_failed
    auto m_fail = dir / "m_fail.json";
    WriteText(m_fail, R"({"version":2,"selections":{"inference":"v1"},"providers":{"v1":{"service":"inference","version":1,"library":"inf_v1.dylib","inputs":{"model":"fail.onnx","runtime":"mock_rt.bin"}}}})");
    auto lock_fail = dir / "m_fail.lock";
    WriteText(lock_fail, klang::cordis::Catalog::Load(m_fail.string(), {}).Resolve("inference").Document());
    Require(k_cordis_app_open_inference_v1(TextOf(m_fail.string()), TextOf(lock_fail.string())).token == 0,
            "failing init_model fails");
    Require(LastErr().find("inference_model_failed") != std::string::npos, "init_model err: " + LastErr());

    // 3b. Failing start() -> activation_failed (L95-96)
    auto prov_fs = dir / "inf_fs.dylib";
    fs::copy_file(mock_inf_path, prov_fs, fs::copy_options::overwrite_existing);
    auto m_fs = dir / "m_fs.json";
    WriteText(m_fs, R"({"version":2,"selections":{"inference":"v1"},"providers":{"v1":{"service":"inference","version":1,"library":"inf_fs.dylib","inputs":{"model":"model.onnx","runtime":"mock_rt.bin"}}}})");
    auto lock_fs = dir / "m_fs.lock";
    WriteText(lock_fs, klang::cordis::Catalog::Load(m_fs.string(), {}).Resolve("inference").Document());
    SetEnvVar("K_MOCK_INF_FAIL_START", "1");
    auto app_fs = k_cordis_app_open_inference_v1(TextOf(m_fs.string()), TextOf(lock_fs.string()));
    UnsetEnvVar("K_MOCK_INF_FAIL_START");
    Require(app_fs.token == 0 && LastErr().find("activation_failed") != std::string::npos,
            "start() failure -> activation_failed: " + LastErr());

    // 3c. Model mutated after VerifyInputs right before LoadModel -> changed_input (L123-124)
    auto model_mut = dir / "mut.onnx";
    WriteText(model_mut, "GOOD_MODEL");
    auto prov_mut = dir / "inf_mut.dylib";
    fs::copy_file(mock_inf_path, prov_mut, fs::copy_options::overwrite_existing);
    auto m_mut = dir / "m_mut.json";
    WriteText(m_mut, R"({"version":2,"selections":{"inference":"v1"},"providers":{"v1":{"service":"inference","version":1,"library":"inf_mut.dylib","inputs":{"model":"mut.onnx","runtime":"mock_rt.bin"}}}})");
    auto lock_mut = dir / "m_mut.lock";
    WriteText(lock_mut, klang::cordis::Catalog::Load(m_mut.string(), {}).Resolve("inference").Document());
    SetEnvVar("K_MOCK_INF_MUTATE_MODEL", model_mut.string().c_str());
    auto app_mut = k_cordis_app_open_inference_v1(TextOf(m_mut.string()), TextOf(lock_mut.string()));
    UnsetEnvVar("K_MOCK_INF_MUTATE_MODEL");
    Require(app_mut.token == 0 && LastErr().find("changed_input") != std::string::npos,
            "mutated model -> changed_input: " + LastErr());

    // 4. Unsupported service (provider depends on diagnostics)
    auto diag_copy = dir / "diag.dylib";
    fs::copy_file(diag_prov_path, diag_copy, fs::copy_options::overwrite_existing);
    auto m_unsup = dir / "m_unsup.json";
    WriteText(m_unsup, R"({"version":2,"selections":{"inference":"v1"},"providers":{
        "d1":{"service":"diagnostics","version":1,"library":"diag.dylib"},
        "v1":{"service":"inference","version":1,"library":"inf_v1.dylib",
              "requires":{"diagnostics":{"minVersion":1,"maxVersion":1}},
              "inputs":{"model":"model.onnx","runtime":"mock_rt.bin"}}}})");
    auto lock_unsup = dir / "m_unsup.lock";
    WriteText(lock_unsup, klang::cordis::Catalog::Load(m_unsup.string(), {}).Resolve("inference").Document());
    Require(k_cordis_app_open_inference_v1(TextOf(m_unsup.string()), TextOf(lock_unsup.string())).token == 0,
            "unsupported dep service fails");
    Require(LastErr().find("unsupported_service") != std::string::npos, "unsupported err: " + LastErr());

    // 5. Full working inference application + hot swap + retired generation workspace accounting!
    auto m_ok = dir / "m_ok.json";
    WriteText(m_ok, R"({"version":2,"selections":{"inference":"v1"},"providers":{
        "v1":{"service":"inference","version":1,"library":"inf_v1.dylib","inputs":{"model":"model.onnx","runtime":"mock_rt.bin"}},
        "v2":{"service":"inference","version":2,"library":"inf_v2.dylib","inputs":{"model":"model.onnx","runtime":"mock_rt.bin"}}
    }})");
    auto cat_ok = klang::cordis::Catalog::Load(m_ok.string(), {});
    auto lock_v1 = dir / "v1.lock";
    auto lock_v2 = dir / "v2.lock";
    WriteText(lock_v1, cat_ok.Resolve("inference", std::string("v1")).Document());
    WriteText(lock_v2, cat_ok.Resolve("inference", std::string("v2")).Document());

    auto app = k_cordis_app_open_inference_v1(TextOf(m_ok.string()), TextOf(lock_v1.string()));
    Require(k_cordis_app_ready_v1(app) == 1, "open inference ok: " + LastErr());

    // Same graph select -> returns 0 (no-op)
    Require(k_cordis_app_select_v1(app, TextOf("v1"), TextOf(lock_v1.string())) == 0, "same graph select -> 0");

    // Layout & workspace
    auto lay = k_cordis_app_inference_layout_v1(app);
    Require(lay.input.elements == 1 && lay.output.elements == 1, "layout 1x1");
    auto ws1 = k_cordis_app_inference_workspace_v1(app);
    Require(ws1.active_measured == 1 && ws1.active.reserved_bytes == 4096, "workspace active measured");

    // Invalid input paths: empty, wrong len, busy (-1), invalid (-2), failed (-3), null req (-4), null task (-5)
    Require(k_cordis_app_infer_v1(app, { nullptr, 0 }).token == 0, "empty input");
    float bad2[2] { 1.0f, 2.0f };
    Require(k_cordis_app_infer_v1(app, { bad2, 2 }).token == 0, "wrong len");
    for (float sentinel : { -1.0f, -2.0f, -3.0f, -4.0f }) {
        Require(k_cordis_app_infer_v1(app, { &sentinel, 1 }).token == 0, "sentinel error");
    }
    float nt = -5.0f;
    auto req_nt = k_cordis_app_infer_v1(app, { &nt, 1 });
    Require(k_cordis_app_inference_ready_v1(req_nt) == 1, "req_nt ready");
    Require(k_cordis_app_inference_task_v1(req_nt).token == 0, "null task fails");
    k_cordis_app_close_inference_v1(req_nt);

    // Normal inference request: keep it pinned across hot-swap to v2 so retired_inference is live!
    float val = 21.0f;
    auto req1 = k_cordis_app_infer_v1(app, { &val, 1 });
    Require(k_cordis_app_inference_ready_v1(req1) == 1, "req1 ready");
    auto task1 = k_cordis_app_inference_task_v1(req1);
    Require(k_cordis_app_inference_task_ready_v1(task1) == 1, "task1 ready");

    // Hot swap to v2 while req1/task1 still hold v1 generation!
    Require(k_cordis_app_select_v1(app, TextOf("v2"), TextOf(lock_v2.string())) == 1,
            "hot swap to v2 ok: " + LastErr());
    auto ws2 = k_cordis_app_inference_workspace_v1(app);
    Require(ws2.retired_count == 1 && ws2.retired_measured == 1 && ws2.retired_reserved_bytes == 4096 &&
            ws2.last_activation_measured == 1 && ws2.last_activation_reserved_bytes == 8192,
            "retired workspace accounting");

    // Run/discard task1 and read output
    k_cordis_app_discard_inference_task_v1(task1);
    float out_v = 0.0f;
    Require(k_cordis_app_inference_output_v1(req1, { &out_v, 1 }) == 1 && out_v == 42.0f, "output == 42");
    k_cordis_app_close_inference_v1(req1);

    // Reusing an artifact path with different bytes triggers Remember changed_input
    WriteText(prov1, "MODIFIED_BYTES");
    auto cat_mod = klang::cordis::Catalog::Load(m_ok.string(), {});
    auto lock_v1_mod = dir / "v1_mod.lock";
    WriteText(lock_v1_mod, cat_mod.Resolve("inference", std::string("v1")).Document());
    Require(k_cordis_app_select_v1(app, TextOf("v1"), TextOf(lock_v1_mod.string())) == -1,
            "reused artifact path fails");
    Require(LastErr().find("changed_input") != std::string::npos, "reused path err: " + LastErr());

#ifdef K_COVERAGE_BUILD
    // Application OOM fallback error recovery & foreign_task OOM recovery
    SetEnvVar("K_TEST_FAULT_INJECT", "cordis.app.oom");
    Require(k_cordis_app_open_inference_v1(TextOf(m_ok.string()), TextOf(lock_v2.string())).token == 0, "app oom fails");
    UnsetEnvVar("K_TEST_FAULT_INJECT");
    Require(LastErr().find("host_error") != std::string::npos, "app oom returns static host_error JSON: " + LastErr());

    float ok_in = 3.0f;
    auto req_oom = k_cordis_app_infer_v1(app, { &ok_in, 1 });
    Require(k_cordis_app_inference_ready_v1(req_oom) == 1, "req_oom ready");
    SetEnvVar("K_TEST_FAULT_INJECT", "cordis.foreign_task.alloc_fail");
    Require(k_cordis_app_inference_task_v1(req_oom).token == 0, "foreign_task OOM returns 0");
    UnsetEnvVar("K_TEST_FAULT_INJECT");
    k_cordis_app_close_inference_v1(req_oom);
#endif

    k_cordis_app_close_v1(app);
}

static void TestGraphValidation(const fs::path &tmp, const std::string &diag_prov_path) {
    using namespace klang::cordis;
    auto dir = tmp / "graph_val";
    fs::create_directories(dir);
    auto lib1 = dir / "p1.dylib";
    auto lib2 = dir / "p2.dylib";
    auto lib3 = dir / "p3.dylib";
    auto lib4 = dir / "p4.dylib";
    fs::copy_file(diag_prov_path, lib1, fs::copy_options::overwrite_existing);
    fs::copy_file(diag_prov_path, lib2, fs::copy_options::overwrite_existing);
    fs::copy_file(diag_prov_path, lib3, fs::copy_options::overwrite_existing);
    fs::copy_file(diag_prov_path, lib4, fs::copy_options::overwrite_existing);

    auto expect_err = [&](auto &&fn, const std::string &want_code, const std::string &what) {
        try {
            fn();
        } catch (const GraphError &e) {
            if (!want_code.empty() && e.code != want_code)
                throw std::runtime_error(what + ": got code " + e.code + " (" + e.msg + ")");
            return;
        }
        throw std::runtime_error(what + ": expected GraphError");
    };

    // Unreadable manifest (L281)
    expect_err([&] { Catalog::Load((dir / "missing.json").string(), {}); }, "unreadable_manifest", "missing manifest");

    // Malformed JSON manifest (L359-360)
    auto m_badjson = dir / "badjson.json";
    WriteText(m_badjson, "{not json");
    expect_err([&] { Catalog::Load(m_badjson.string(), {}); }, "invalid_manifest", "bad json");

    // Unknown field (L31), empty string (L46), non-positive version (L59), invalid linked (L296), reserved id (L305)
    auto m_unk = dir / "unk.json";
    WriteText(m_unk, R"({"version":2,"bogus":1,"selections":{},"providers":{}})");
    expect_err([&] { Catalog::Load(m_unk.string(), {}); }, "invalid_manifest", "unknown field");

    auto m_empty = dir / "empty_s.json";
    WriteText(m_empty, R"({"version":1,"diagnostics":"a","providers":{"a":""}})");
    expect_err([&] { Catalog::Load(m_empty.string(), {}); }, "invalid_manifest", "empty string");

    auto m_ver0 = dir / "ver0.json";
    WriteText(m_ver0, R"({"version":0,"providers":{}})");
    expect_err([&] { Catalog::Load(m_ver0.string(), {}); }, "invalid_manifest", "version 0");

    auto m_min = dir / "min.json";
    WriteText(m_min, R"({"version":2,"selections":{},"providers":{"bad id!":{"service":"s","version":1,"library":"p1.dylib"}}})");
    expect_err([&] { Catalog::Load(m_min.string(), {}); }, "invalid_manifest", "invalid provider id");

    auto m_ok = dir / "ok.json";
    WriteText(m_ok, R"({"version":2,"selections":{"s":"a"},"providers":{"a":{"service":"s","version":1,"library":"p1.dylib"}}})");
    LinkedProvider bad_lp[] = { { "", "s", 1, lib1.string() } };
    expect_err([&] { Catalog::Load(m_ok.string(), bad_lp); },
               "invalid_manifest", "invalid linked provider");

    // Version range mismatch (L406) & diamond conflict (L415-416)
    auto m_range = dir / "range.json";
    WriteText(m_range, R"({"version":2,"selections":{"a":"p1"},"providers":{
        "p1":{"service":"a","version":1,"library":"p1.dylib","requires":{"b":{"minVersion":5,"maxVersion":6}}},
        "p2":{"service":"b","version":1,"library":"p2.dylib"}}})");
    expect_err([&] { Catalog::Load(m_range.string(), {}).Resolve("a"); }, "incompatible_version", "range mismatch");

    auto m_conflict = dir / "conflict.json";
    WriteText(m_conflict, R"({"version":2,"selections":{"root":"r"},"providers":{
        "r":{"service":"root","version":1,"library":"p1.dylib","requires":{"left":{"minVersion":1,"maxVersion":1},"right":{"minVersion":1,"maxVersion":1}}},
        "l":{"service":"left","version":1,"library":"p2.dylib","requires":{"leaf":{"minVersion":1,"maxVersion":1}}},
        "ri":{"service":"right","version":1,"library":"p3.dylib","requires":{"leaf":{"minVersion":2,"maxVersion":2}}},
        "lf1":{"service":"leaf","version":1,"library":"p4.dylib"}}})");
    auto lib5 = dir / "p5.dylib";
    fs::copy_file(diag_prov_path, lib5, fs::copy_options::overwrite_existing);
    WriteText(m_conflict, R"({"version":2,"selections":{"root":"r"},"providers":{
        "r":{"service":"root","version":1,"library":"p1.dylib","requires":{"left":{"minVersion":1,"maxVersion":1},"right":{"minVersion":1,"maxVersion":1}}},
        "l":{"service":"left","version":1,"library":"p2.dylib","requires":{"leaf":{"minVersion":1,"maxVersion":1}}},
        "ri":{"service":"right","version":1,"library":"p3.dylib","requires":{"leaf":{"minVersion":2,"maxVersion":2}}},
        "lf1":{"service":"leaf","version":1,"library":"p4.dylib"},
        "lf2":{"service":"leaf","version":2,"library":"p5.dylib"}}})");
    expect_err([&] { Catalog::Load(m_conflict.string(), {}).Resolve("root"); }, "conflicting_provider", "diamond conflict");

    // VerifyLock edge cases: wrong lock root/version (L225), float/bool/null in lock (L146, L162-165),
    // stale artifact path (L247)
    auto g = Catalog::Load(m_ok.string(), {}).Resolve("s");
    auto lock_bad_ver = dir / "lock_bad_ver.json";
    WriteText(lock_bad_ver, R"({"identity":"sha256:0","graph":{"version":2,"root":"s","nodes":[]}})");
    expect_err([&] { g.VerifyLock(lock_bad_ver.string()); }, "invalid_lock", "wrong lock version");

    auto lock_bad_flt = dir / "lock_bad_flt.json";
    WriteText(lock_bad_flt, R"({"identity":"sha256:0","graph":{"version":1,"root":"s","nodes":[{"x":1.5}]}})");
    expect_err([&] { g.VerifyLock(lock_bad_flt.string()); }, "invalid_lock", "lock float value");

    auto lock_bad_bool = dir / "lock_bad_bool.json";
    WriteText(lock_bad_bool, R"({"identity":"sha256:0","graph":{"version":1,"root":"s","nodes":[{"x":true}]}})");
    expect_err([&] { g.VerifyLock(lock_bad_bool.string()); }, "invalid_lock", "lock bool value");

    auto lock_diff_art = dir / "lock_diff_art.json";
    std::string doc = g.Document();
    WriteText(lock_diff_art, doc);
    WriteText(lib1, "MUTATED_PROVIDER_BYTES");
    auto g_mut = Catalog::Load(m_ok.string(), {}).Resolve("s");
    expect_err([&] { g_mut.VerifyLock(lock_diff_art.string()); }, "stale_lock", "lock diff artifact");
}

template<class Fn>
static Fn Sym(const klang::SharedLibrary &lib, const char *name) {
    return reinterpret_cast<Fn>(lib.Symbol(name));
}

static void TestAppAndTcpEdgeCases(const fs::path &tmp, const std::string &incompat_path,
                                   const std::string &tcp_read_path) {
    if (tcp_read_path.empty()) return;
    auto dir = tmp / "app_tcp";
    fs::create_directories(dir);
    auto tcp_copy = dir / "tcp.dylib";
    auto inc_copy = dir / "inc.dylib";
    fs::copy_file(tcp_read_path, tcp_copy, fs::copy_options::overwrite_existing);
    fs::copy_file(incompat_path, inc_copy, fs::copy_options::overwrite_existing);

    // Incompatible ABI provider in Application::Start
    auto m_inc = dir / "inc.json";
    WriteText(m_inc, R"({"version":2,"selections":{"tcp.stream":"s"},"providers":{"s":{"service":"tcp.stream","version":1,"library":"inc.dylib"}}})");
    auto l_inc = dir / "inc.lock";
    WriteText(l_inc, klang::cordis::Catalog::Load(m_inc.string(), {}).Resolve("tcp.stream").Document());
    Require(k_cordis_app_open_v1(TextOf(m_inc.string()), TextOf(l_inc.string())).token == 0, "incompat ABI fails");
    Require(LastErr().find("incompatible_abi") != std::string::npos ||
            LastErr().find("activation_failed") != std::string::npos, "incompat err: " + LastErr());

    // Valid tcp.stream application -> query graph/provider, call infer -> inference_unavailable,
    // adopt invalid capacity -> stream_open_failed, double pump -> stream_pump_failed
    auto m_tcp = dir / "tcp.json";
    WriteText(m_tcp, R"({"version":2,"selections":{"tcp.stream":"s"},"providers":{"s":{"service":"tcp.stream","version":1,"library":"tcp.dylib"}}})");
    auto l_tcp = dir / "tcp.lock";
    WriteText(l_tcp, klang::cordis::Catalog::Load(m_tcp.string(), {}).Resolve("tcp.stream").Document());
    auto app = k_cordis_app_open_v1(TextOf(m_tcp.string()), TextOf(l_tcp.string()));
    Require(k_cordis_app_ready_v1(app) == 1, "open tcp app ok: " + LastErr());
    auto glen = k_cordis_app_graph_v1(app, { nullptr, 0 });
    Require(glen > 0, "app graph len > 0");
    std::vector<uint8_t> gbuf((size_t)glen);
    Require(k_cordis_app_graph_v1(app, { gbuf.data(), glen }) == glen, "app graph copy");
    auto plen = k_cordis_app_provider_v1(app, { nullptr, 0 });
    Require(plen == 1, "app provider len == 1");
    float fv = 1.0f;
    Require(k_cordis_app_infer_v1(app, { &fv, 1 }).token == 0, "infer on tcp app fails");
    Require(LastErr().find("inference_unavailable") != std::string::npos, "infer unavail: " + LastErr());

    // Adopt with capacity=0 -> stream_open_failed
    cordis_tcp::Socket sp0[2] { cordis_tcp::invalid_socket, cordis_tcp::invalid_socket };
    MakeSocketPair(sp0);
    Require(k_cordis_app_adopt_v1(app, { (uint64_t)sp0[0] }, 0).token == 0, "cap 0 fails");
    Require(LastErr().find("stream_open_failed") != std::string::npos, "cap 0 err: " + LastErr());
    CloseSock(sp0[1]);

    // Adopt valid socket, check reader_provider, double pump fails, take bad args fails
    cordis_tcp::Socket sp1[2] { cordis_tcp::invalid_socket, cordis_tcp::invalid_socket };
    MakeSocketPair(sp1);
    auto rdr = k_cordis_app_adopt_v1(app, { (uint64_t)sp1[0] }, 2);
    Require(k_cordis_app_reader_ready_v1(rdr) == 1, "adopt ok");
    Require(k_cordis_app_reader_provider_v1(rdr, { nullptr, 0 }) == 1, "reader provider");
    Require(k_cordis_app_take_v1(rdr, { nullptr, 0 }).status == K_TCP_STREAM_ERROR, "take bad buf");
    auto t1 = k_cordis_app_pump_v1(rdr);
    Require(k_cordis_app_task_ready_v1(t1) == 1, "first pump ok");
    Require(k_cordis_app_pump_v1(rdr).token == 0, "second pump fails");
    Require(LastErr().find("stream_pump_failed") != std::string::npos, "second pump err: " + LastErr());
    k_cordis_app_discard_task_v1(t1);
    k_cordis_app_close_reader_v1(rdr);
    CloseSock(sp1[1]);
    k_cordis_app_close_v1(app);

    // Direct C ABI tests on k_cordis_tcp_read for tcp_stream.cpp & tcp_read.cpp edge cases
    klang::SharedLibrary lib(tcp_read_path);
    auto get_stream = Sym<const k_cordis_tcp_stream_api *(*)()>(lib, K_CORDIS_TCP_STREAM_ENTRY);
    auto get_read = Sym<const k_cordis_tcp_read_api *(*)()>(lib, "k_cordis_tcp_read_v1");
    auto *sapi = get_stream();
    auto *rapi = get_read();
    void *sst = nullptr, *rst = nullptr;
    Require(sapi->start(&sst) == 0 && rapi->start(&rst) == 0, "tcp api start");

    // open_stream invalid token / invalid capacity
    Require(sapi->open(sst, ~uint64_t(0), 1) == nullptr, "invalid token");
    cordis_tcp::Socket sp2[2] { cordis_tcp::invalid_socket, cordis_tcp::invalid_socket };
    MakeSocketPair(sp2);
    Require(sapi->open(sst, (uint64_t)sp2[0], 0) == nullptr, "cap 0");
    Require(sapi->open(sst, (uint64_t)sp2[0], K_TCP_STREAM_MAX_CAPACITY + 1) == nullptr, "cap > max");

    // take_stream bad args, close_stream while pump_live (deferred delete in finish), Finish(K_TASK_FAILED)
    auto *st = sapi->open(sst, (uint64_t)sp2[0], 2);
    Require(st != nullptr, "open_stream ok");
    Require(sapi->take(sst, st, nullptr, 0).status == K_TCP_STREAM_ERROR, "take null buf");
    auto *ft = sapi->pump(sst, st);
    Require(ft != nullptr && sapi->pump(sst, st) == nullptr, "double pump null");
    // Close reader while pump is live -> sets reader_open=false and calls Cancel; finish deletes stream!
    sapi->close(sst, st);
    ft->finish(ft->frame, K_TASK_FAILED, false);
    CloseSock(sp2[1]);

    // Stream Poll on a bad fd -> received.count < 0 -> K_TCP_STREAM_ERROR
    cordis_tcp::Socket sp3[2] { cordis_tcp::invalid_socket, cordis_tcp::invalid_socket };
    MakeSocketPair(sp3);
    cordis_tcp::Socket closed_fd = sp3[0];
    CloseSock(sp3[0]);
    CloseSock(sp3[1]);
    auto *st_err = sapi->open(sst, (uint64_t)closed_fd, 2);
    Require(st_err != nullptr, "open_stream closed fd");
    auto *ft_err = sapi->pump(sst, st_err);
    k_tcp_stream_read_result sres {};
    k_task_poll p = K_TASK_POLL_PENDING;
    for (int i = 0; i < 100 && p == K_TASK_POLL_PENDING; ++i) {
        p = ft_err->poll(ft_err->frame, &sres);
        if (p == K_TASK_POLL_PENDING) std::this_thread::sleep_for(5ms);
    }
    Require(p == K_TASK_POLL_READY && sres.status == K_TCP_STREAM_ERROR, "stream bad fd error");
    ft_err->finish(ft_err->frame, K_TASK_SUCCEEDED, true);
    sapi->close(sst, st_err);

    // tcp_read invalid token & bad fd error & cancel before start
    Require(rapi->receive(rst, ~uint64_t(0)) == nullptr, "tcp_read invalid token");
    cordis_tcp::Socket sp4[2] { cordis_tcp::invalid_socket, cordis_tcp::invalid_socket };
    MakeSocketPair(sp4);
    auto *rt_canc = rapi->receive(rst, (uint64_t)sp4[0]);
    Require(rt_canc != nullptr && rt_canc->drain(rt_canc->frame), "drain before start");
    rt_canc->request_cancel(rt_canc->frame);
    rt_canc->finish(rt_canc->frame, K_TASK_CANCELLED, false);
    CloseSock(sp4[1]);

    cordis_tcp::Socket sp5[2] { cordis_tcp::invalid_socket, cordis_tcp::invalid_socket };
    MakeSocketPair(sp5);
    cordis_tcp::Socket bad_rfd = sp5[0];
    CloseSock(sp5[0]);
    CloseSock(sp5[1]);
    auto *rt_err = rapi->receive(rst, (uint64_t)bad_rfd);
    k_tcp_read_result rres {};
    p = K_TASK_POLL_PENDING;
    for (int i = 0; i < 100 && p == K_TASK_POLL_PENDING; ++i) {
        p = rt_err->poll(rt_err->frame, &rres);
        if (p == K_TASK_POLL_PENDING) std::this_thread::sleep_for(5ms);
    }
    Require(p == K_TASK_POLL_READY && rres.status == K_TCP_READ_ERROR, "tcp_read bad fd error");
    rt_err->finish(rt_err->frame, K_TASK_SUCCEEDED, true);

    // tcp_read clean EOF (exercises CancelableRead saw_close on Windows too)
    cordis_tcp::Socket sp_eof[2] { cordis_tcp::invalid_socket, cordis_tcp::invalid_socket };
    MakeSocketPair(sp_eof);
    auto *rt_eof = rapi->receive(rst, (uint64_t)sp_eof[0]);
    std::thread eof_closer([s = sp_eof[1]] {
        std::this_thread::sleep_for(20ms);
        CloseSock(s);
    });
    k_tcp_read_result eof_res {};
    p = K_TASK_POLL_PENDING;
    for (int i = 0; i < 200 && p == K_TASK_POLL_PENDING; ++i) {
        p = rt_eof->poll(rt_eof->frame, &eof_res);
        if (p == K_TASK_POLL_PENDING) std::this_thread::sleep_for(5ms);
    }
    eof_closer.join();
    Require(p == K_TASK_POLL_READY && eof_res.status == K_TCP_READ_EOF, "tcp_read clean EOF");
    rt_eof->finish(rt_eof->frame, K_TASK_SUCCEEDED, true);

#ifdef K_COVERAGE_BUILD
    // Fault-injection recovery tests for tcp_stream & tcp_read alloc/thread failures
    cordis_tcp::Socket sp6[2] { cordis_tcp::invalid_socket, cordis_tcp::invalid_socket };
    MakeSocketPair(sp6);
    SetEnvVar("K_TEST_FAULT_INJECT", "cordis.tcp_stream.alloc_fail");
    Require(sapi->open(sst, (uint64_t)sp6[0], 2) == nullptr, "tcp_stream alloc_fail");
    UnsetEnvVar("K_TEST_FAULT_INJECT");
    auto *st_tf = sapi->open(sst, (uint64_t)sp6[0], 2);
    auto *ft_tf = sapi->pump(sst, st_tf);
    SetEnvVar("K_TEST_FAULT_INJECT", "cordis.tcp_stream.thread_fail");
    k_tcp_stream_read_result tf_res {};
    Require(ft_tf->poll(ft_tf->frame, &tf_res) == K_TASK_POLL_READY && tf_res.status == K_TCP_STREAM_ERROR,
            "tcp_stream thread_fail");
    UnsetEnvVar("K_TEST_FAULT_INJECT");
    ft_tf->finish(ft_tf->frame, K_TASK_SUCCEEDED, true);
    sapi->close(sst, st_tf);
    CloseSock(sp6[1]);

    cordis_tcp::Socket sp7[2] { cordis_tcp::invalid_socket, cordis_tcp::invalid_socket };
    MakeSocketPair(sp7);
    SetEnvVar("K_TEST_FAULT_INJECT", "cordis.tcp_read.alloc_fail");
    Require(rapi->receive(rst, (uint64_t)sp7[0]) == nullptr, "tcp_read alloc_fail");
    UnsetEnvVar("K_TEST_FAULT_INJECT");
    auto *rt_tf = rapi->receive(rst, (uint64_t)sp7[0]);
    SetEnvVar("K_TEST_FAULT_INJECT", "cordis.tcp_read.thread_fail");
    k_tcp_read_result rtf_res {};
    Require(rt_tf->poll(rt_tf->frame, &rtf_res) == K_TASK_POLL_ERROR, "tcp_read thread_fail");
    UnsetEnvVar("K_TEST_FAULT_INJECT");
    rt_tf->finish(rt_tf->frame, K_TASK_FAILED, true);
    CloseSock(sp7[1]);
#endif

    sapi->stop(sst);
    rapi->stop(rst);
}

static void TestGuestRuntimes(const std::string &py_rt_path, const std::string &ts_rt_path) {
    using namespace klang::cordis::guest;
    auto sl = [](const char *s) -> Slice { return { s, (int64_t)std::strlen(s) }; };

    if (!py_rt_path.empty()) {
        klang::SharedLibrary lib(py_rt_path);
        auto fn_new = Sym<Handle(*)()>(lib, "k_cordis_python_new_v1");
        auto fn_valid = Sym<int32_t(*)(Handle)>(lib, "k_cordis_python_valid_v1");
        auto fn_drop = Sym<void(*)(Handle)>(lib, "k_cordis_python_drop_v1");
        auto fn_int = Sym<int32_t(*)(Handle, Slice, int64_t)>(lib, "k_cordis_python_integer_v1");
        auto fn_slice = Sym<int32_t(*)(Handle, Slice, Slice, int32_t)>(lib, "k_cordis_python_slice_v1");
        auto fn_eval = Sym<int32_t(*)(Handle, Slice, Slice, int64_t, int32_t)>(lib, "k_cordis_python_eval_v1");
        auto fn_size = Sym<int64_t(*)(Handle)>(lib, "k_cordis_python_result_size_v1");
        auto fn_copy = Sym<void(*)(Handle, Buffer)>(lib, "k_cordis_python_result_copy_v1");

        // Null handle & invalid args (covers guest_call.h & python_runtime.cpp guard checks)
        Require(fn_valid({ 0 }) == 0, "py invalid handle");
        Require(fn_int({ 0 }, sl("x"), 1) == 0, "py int null handle");
        Require(fn_slice({ 0 }, sl("x"), sl("a"), 1) == 0, "py slice null handle");
        Require(fn_eval({ 0 }, sl("answer=1"), sl("f.py"), 1, 0) == -1, "py eval null handle");
        auto h = fn_new();
        Require(fn_valid(h) == 1, "py valid handle");
        Require(fn_int(h, { nullptr, 3 }, 1) == 0, "py int bad slice");
        Require(fn_slice(h, sl("x"), sl("a"), 99) == 0, "py slice bad kind");
        Require(fn_eval(h, { nullptr, 3 }, sl("f.py"), 1, 0) == -1, "py eval bad code");
        Require(fn_eval(h, sl("answer=1"), sl("f.py"), 0, 0) == -1, "py eval line 0");
        Require(fn_eval(h, sl("answer=1"), sl("f.py"), 1, 99) == -1, "py eval kind 99");
        Slice with_nul { "a\0b", 3 };
        Require(fn_eval(h, with_nul, sl("f.py"), 1, 0) == -1, "py eval NUL in code");

        // Syntax error in Evaluate
        Require(fn_eval(h, sl("answer = ("), sl("bad.py"), 1, 0) == 0, "py syntax err");
        Require(fn_size(h) > 0, "py syntax err text");
        // Copy with wrong length / null buffer is safe no-op
        fn_copy(h, { nullptr, 0 });
        char small_buf[2] {};
        fn_copy(h, { small_buf, 1 });

        // Surrogate return string for Kind::Text -> Unicode sets error -> fail()
        Require(fn_eval(h, sl("answer = '\\ud800'"), sl("sur.py"), 1, int(Kind::Text)) == 0, "py surrogate fail");

        // Monkey-patch traceback to fail -> exercises PythonError() fallback L35-39
        Require(fn_eval(h, sl("import sys\nsys.modules['traceback'] = None\nraise ValueError('fb_err')\n"),
                        sl("fb.py"), 1, int(Kind::Integer)) == 0, "py traceback fallback");
        // Restore traceback module so future Python tests aren't affected
        fn_eval(h, sl("import sys\nsys.modules.pop('traceback', None)\nanswer = 1\n"),
                sl("fix.py"), 1, int(Kind::Integer));

        // Invalid UTF-8 text input -> Value() returns null -> fail()
        auto h2 = fn_new();
        Slice bad_utf8 { "\xff\xfe", 2 };
        Require(fn_slice(h2, sl("t"), bad_utf8, int(Kind::Text)) == 1, "py add bad utf8");
        Require(fn_eval(h2, sl("answer = t"), sl("u.py"), 1, int(Kind::Text)) == 0, "py bad utf8 eval fails");
#ifdef K_COVERAGE_BUILD
        // Fault-injection recovery for guest_call OOM and python_runtime init/eval OOM
        SetEnvVar("K_TEST_FAULT_INJECT", "cordis.guest.oom");
        Require(fn_int(h2, sl("k"), 1) == 0 && fn_slice(h2, sl("k"), sl("v"), int(Kind::Text)) == 0, "guest oom");
        SetEnvVar("K_TEST_FAULT_INJECT", "cordis.py_rt.init_fail");
        Require(fn_eval(h2, sl("answer = 1"), sl("i.py"), 1, int(Kind::Integer)) == 0, "py init_fail");
        SetEnvVar("K_TEST_FAULT_INJECT", "cordis.py_rt.oom");
        Require(fn_eval(h2, sl("answer = 1"), sl("o.py"), 1, int(Kind::Integer)) == -1, "py eval oom");
        UnsetEnvVar("K_TEST_FAULT_INJECT");
#endif
        fn_drop(h2);
        fn_drop(h);
    }

    if (!ts_rt_path.empty()) {
        klang::SharedLibrary lib(ts_rt_path);
        auto fn_new = Sym<Handle(*)()>(lib, "k_cordis_typescript_new_v1");
        auto fn_valid = Sym<int32_t(*)(Handle)>(lib, "k_cordis_typescript_valid_v1");
        auto fn_drop = Sym<void(*)(Handle)>(lib, "k_cordis_typescript_drop_v1");
        auto fn_int = Sym<int32_t(*)(Handle, Slice, int64_t)>(lib, "k_cordis_typescript_integer_v1");
        auto fn_slice = Sym<int32_t(*)(Handle, Slice, Slice, int32_t)>(lib, "k_cordis_typescript_slice_v1");
        auto fn_eval = Sym<int32_t(*)(Handle, Slice, Slice, int64_t, int32_t)>(lib, "k_cordis_typescript_eval_v1");
        auto fn_copy = Sym<void(*)(Handle, Buffer)>(lib, "k_cordis_typescript_result_copy_v1");

        Require(fn_valid({ 0 }) == 0, "ts invalid handle");
        Require(fn_eval({ 0 }, sl("{}"), sl("f.ts"), 1, 0) == -1, "ts eval null handle");
        auto h = fn_new();
        Require(fn_valid(h) == 1, "ts valid handle");
        Require(fn_int(h, { nullptr, 2 }, 1) == 0, "ts int bad slice");
        Require(fn_slice(h, sl("x"), sl("a"), 99) == 0, "ts slice bad kind");
        Require(fn_eval(h, sl("{}"), sl("f.ts"), 0, 0) == -1, "ts eval line 0");
        Require(fn_eval(h, sl("{}"), sl("f.ts"), 1, 99) == -1, "ts eval kind 99");
        // Bad JSON packet -> catch (...) -> -1
        Require(fn_eval(h, sl("{not json"), sl("f.ts"), 1, 0) == -1, "ts bad json -> -1");
        // Throwing getter on exports.answer -> answer.Failed() -> fail()
        const char *getter_pkt =
            R"({"javascript":"Object.defineProperty(exports,'answer',{get(){throw new Error('get_boom');}});","source_map":"{\"mappings\":\"\"}"})";
        Require(fn_eval(h, sl(getter_pkt), sl("g.ts"), 1, 0) == 0, "ts throwing getter fails");
#ifdef K_COVERAGE_BUILD
        // Fault-injection recovery for ts_rt no_ctx, def_exports, def_input
        const char *ok_pkt = R"({"javascript":"exports.answer = 1n;","source_map":"{\"mappings\":\"\"}"})";
        Require(fn_int(h, sl("a"), 7) == 1, "ts add int");
        for (const char *tag : { "cordis.ts_rt.no_ctx", "cordis.ts_rt.def_exports", "cordis.ts_rt.def_input" }) {
            SetEnvVar("K_TEST_FAULT_INJECT", tag);
            Require(fn_eval(h, sl(ok_pkt), sl("f.ts"), 1, 0) == 0, std::string("ts fault ") + tag);
        }
        UnsetEnvVar("K_TEST_FAULT_INJECT");
#endif
        fn_copy(h, { nullptr, 0 });
        fn_drop(h);
    }
}

static void TestTsProjectAndFrontend(const std::string &proj_path, const std::string &fe_path) {
    auto tx = [](const char *s) -> k_cordis_text { return { s, std::strlen(s) }; };

    if (!proj_path.empty()) {
        klang::SharedLibrary lib(proj_path);
        auto get_api = Sym<const k_cordis_typescript_project_v1_api *(*)()>(lib, K_CORDIS_TYPESCRIPT_PROJECT_ENTRY);
        auto *api = get_api();
        void *st = nullptr;
        Require(api->start(&st) == 0, "ts project start");

        struct MockHost {
            int mode = 0; // 0: compile fails; 1: write fails; 2: write throws; 3: read throws in Normalize; 4: compile throws in Load; 5: read throws in Run; 6: emit twice
            std::string entry_src;
            std::string dep_src;
            std::string last_err;
            static int32_t Read(void *opaque, k_cordis_text path, k_cordis_source_v1 *out, k_cordis_text *) {
                auto &h = *static_cast<MockHost *>(opaque);
                std::string_view p(path.data, path.size);
                if (h.mode == 5) throw std::runtime_error("entry read boom");
                if (h.mode == 3 && p != "entry.mjs") throw std::runtime_error("norm read boom");
                if (p == "entry.ts" || p == "entry.mjs") {
                    *out = { path, { h.entry_src.data(), h.entry_src.size() } };
                    return 0;
                }
                *out = { { "dep.ts", 6 }, { h.dep_src.data(), h.dep_src.size() } };
                return 0;
            }
            static int32_t Write(void *opaque, int32_t, k_cordis_text) {
                auto &h = *static_cast<MockHost *>(opaque);
                if (h.mode == 2) throw std::runtime_error("write boom");
                return h.mode == 1 ? 0 : 1;
            }
            static int32_t Compile(void *opaque, k_cordis_source_v1, k_cordis_ts_emit_module_v1 emit, void *sink) {
                auto &h = *static_cast<MockHost *>(opaque);
                if (h.mode == 0) return 1;
                if (h.mode == 4) throw std::runtime_error("load compile boom");
                k_cordis_ts_compiled_v1 c { { "export const x = 1;", 19 }, { "{\"mappings\":\"\"}", 15 }, { nullptr, 0 } };
                if (h.mode == 6) {
                    emit(sink, &c);
                    emit(sink, &c); // second emit -> returns 0 (L23)
                    return 0;
                }
                return emit(sink, &c) ? 0 : 1;
            }
            static int32_t Error(void *opaque, k_cordis_text text) {
                static_cast<MockHost *>(opaque)->last_err.assign(text.data, text.size);
                return 1;
            }
        };

        auto run_case = [&](int mode, const char *entry_name, const char *src, bool expect_fail, const char *want) {
            MockHost host { mode, src, "export const y = 2;", {} };
            k_cordis_ts_project_request_v1 req { tx(entry_name), &host, MockHost::Read, MockHost::Write, MockHost::Compile, MockHost::Error };
            auto rc = api->run(st, &req);
            if (expect_fail) {
                Require(rc != 0, std::string("expected fail for mode ") + std::to_string(mode));
                if (want) Require(host.last_err.find(want) != std::string::npos,
                                  "mode " + std::to_string(mode) + " err: " + host.last_err);
            } else {
                Require(rc == 0, "expected ok for mode " + std::to_string(mode) + ": " + host.last_err);
            }
        };

        run_case(0, "entry.ts", "export const a = 1;", true, "frontend failed");      // L59
        run_case(1, "entry.mjs", "console.log('hi');", true, "cannot write console");  // L130
        run_case(2, "entry.mjs", "console.log('hi');", true, "cannot format console"); // L132-133
        run_case(3, "entry.mjs", "import './dep.ts';", true, "cannot resolve");        // L90-91
        run_case(4, "entry.mjs", "import './dep.ts';", true, "cannot compile");        // L104-105
        run_case(5, "entry.mjs", "console.log('hi');", true, "cannot execute");        // L202-203
        run_case(6, "entry.ts", "export const a = 1;", false, nullptr);                // L23
#ifdef K_COVERAGE_BUILD
        SetEnvVar("K_TEST_FAULT_INJECT", "cordis.ts_proj.emit_oom");
        run_case(6, "entry.ts", "export const a = 1;", true, "frontend failed");       // L30-31
        SetEnvVar("K_TEST_FAULT_INJECT", "cordis.ts_proj.rej_oom");
        run_case(6, "entry.mjs", "Promise.reject(new Error('x'));", true, "cannot track"); // L147-148
        UnsetEnvVar("K_TEST_FAULT_INJECT");
#endif
        api->stop(st);
    }

    if (!fe_path.empty()) {
        klang::SharedLibrary lib(fe_path);
        auto get_api = Sym<const k_cordis_typescript_frontend_v1_api *(*)()>(lib, K_CORDIS_TYPESCRIPT_FRONTEND_ENTRY);
        auto *api = get_api();
        void *st = nullptr;
        Require(api->start(&st) == 0, "ts frontend start");

        auto ok_ts = "var ts = { ScriptTarget: { ES2022: 9 }, ModuleKind: { ESNext: 99, CommonJS: 1 }, "
                     "DiagnosticCategory: { Error: 1 }, transpileModule() { return { diagnostics: [], outputText: 'x', sourceMapText: '{}' }; } };";
        auto noop_err = [](void *, k_cordis_text) -> int32_t { return 1; };
#ifdef K_COVERAGE_BUILD
        SetEnvVar("K_TEST_FAULT_INJECT", "cordis.ts_fe.cfg_oom");
        Require(api->configure(st, tx(ok_ts), noop_err, nullptr) != 0, "fe configure oom");
        UnsetEnvVar("K_TEST_FAULT_INJECT");
#endif
        Require(api->configure(st, tx(ok_ts), noop_err, nullptr) == 0, "fe configure mock ok");
        auto throwing_emit = [](void *, const k_cordis_ts_compiled_v1 *) -> int32_t {
            throw std::runtime_error("emit boom");
        };
        k_cordis_source_v1 mod { tx("m.ts"), tx("const x = 1;") };
        Require(api->compile(st, mod, throwing_emit, nullptr) != 0, "fe compile throwing emit -> 1");
        api->stop(st);
    }
}

int main(int argc, char **argv) {
#ifdef _MSC_VER
    _CrtSetReportMode(_CRT_WARN, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_WARN, _CRTDBG_FILE_STDERR);
    _CrtSetReportMode(_CRT_ERROR, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_ERROR, _CRTDBG_FILE_STDERR);
    _CrtSetReportMode(_CRT_ASSERT, _CRTDBG_MODE_FILE);
    _CrtSetReportFile(_CRT_ASSERT, _CRTDBG_FILE_STDERR);
    _set_abort_behavior(0, _WRITE_ABORT_MSG | _CALL_REPORTFAULT);
#endif
    struct NetGuard {
        void *state = nullptr;
        NetGuard() { Require(cordis_tcp::Start(&state) == 0, "tcp::Start"); }
        ~NetGuard() { cordis_tcp::Stop(state); }
    };
    try {
        NetGuard net_guard;
        Require(argc >= 3 && argc <= 10,
                "usage: k_cordis_unit_test <mock_inf> <diag_a> [diag_failed] [diag_incompat] [tcp_read] [py_rt] [ts_rt] [ts_proj] [ts_fe]");
        auto stamp = (long long)std::chrono::steady_clock::now().time_since_epoch().count();
        auto tmp = fs::temp_directory_path() / ("k_cordis_unit_" + std::to_string(stamp));
        fs::create_directories(tmp);
        TestGatewayNet();
        TestApplicationHost(tmp, argv[1], argv[2]);
        TestGraphValidation(tmp, argv[2]);
        if (argc >= 6) TestAppAndTcpEdgeCases(tmp, argv[4], argv[5]);
        TestGuestRuntimes(argc >= 7 ? argv[6] : "", argc >= 8 ? argv[7] : "");
        TestTsProjectAndFrontend(argc >= 9 ? argv[8] : "", argc >= 10 ? argv[9] : "");
        std::error_code ec;
        fs::remove_all(tmp, ec);
        std::printf("cordis_unit_test ok\n");
        return 0;
    } catch (const klang::CompileError &e) {
        std::fprintf(stderr, "cordis_unit_test CompileError: %s\n", e.msg.c_str());
        return 1;
    } catch (const std::exception &e) {
        std::fprintf(stderr, "cordis_unit_test failed: %s\n", e.what());
        return 1;
    }
}
