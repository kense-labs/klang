// The K standard library: `net`: minimal Unix domain and TCP socket primitives
// backed by POSIX sockets in src/runtime/runtime_os.h.

namespace net;

import std;
import os;

// Connect to a Unix domain stream socket. Returns a positive handle, or -1.
extern fn connect_unix(path: const u8[:]) -> i64 = "k_net_connect_unix";

// Connect to a local IPC pipe (Unix domain socket on POSIX, Named Pipe on Windows). Returns > 0 or -1.
extern fn connect_pipe(path: const u8[:], timeout_ms: i32) -> i64 = "k_net_connect_pipe";

// Connect to host:port over TCP. timeout_ms <= 0 waits for OS default. Returns > 0 or -1.
extern fn connect_tcp(host: const u8[:], port: i32, timeout_ms: i32) -> i64 = "k_net_connect_tcp";

// Bind and listen on host:port (port 0 chooses an ephemeral port). Returns > 0 or -1.
extern fn listen_tcp(host: const u8[:], port: i32) -> i64 = "k_net_listen_tcp";

// Bind a UDP (SOCK_DGRAM) socket on host:port (port 0 chooses an ephemeral port). Returns > 0 or -1.
extern fn bind_udp(host: const u8[:], port: i32) -> i64 = "k_net_bind_udp";

// Receive one UDP datagram (up to max bytes) into out, appending sender IP to peer_host and setting peer_port.
// timeout_ms < 0 blocks; 0 is non-blocking; > 0 polls up to timeout_ms. Returns >= 0 bytes, -2 timeout/would-block, -1 error.
extern fn recvfrom(fd: i64, out: u8[>..]&, max: i64, peer_host: u8[>..]&, peer_port: i32&, timeout_ms: i32) -> i64 = "k_net_recvfrom";

// Non-blocking UDP datagram receive. Returns >= 0 bytes, -2 would-block, -1 error.
extern fn recvfrom_some(fd: i64, out: u8[>..]&, max: i64, peer_host: u8[>..]&, peer_port: i32&) -> i64 = "k_net_recvfrom_some";

// Send one UDP datagram to host:port. Returns bytes sent (>= 0), or -1 on error.
extern fn sendto(fd: i64, data: const u8[:], host: const u8[:], port: i32) -> i64 = "k_net_sendto";

// Non-blocking UDP datagram send. Returns bytes sent (>= 0), -2 would-block, or -1 error.
extern fn sendto_some(fd: i64, data: const u8[:], host: const u8[:], port: i32) -> i64 = "k_net_sendto_some";

// Bound local port of a listener or socket handle, or -1.
extern fn local_port(handle: i64) -> i32 = "k_net_local_port";

// Append bound local IP address to host_out and store local port in port_out.
extern fn local_addr(fd: i64, host_out: u8[>..]&, port_out: i32&) -> bool = "k_net_local_addr";

// Append connected peer IP address to host_out and store peer port in port_out.
extern fn peer_addr(fd: i64, host_out: u8[>..]&, port_out: i32&) -> bool = "k_net_peer_addr";

// Enable/disable TCP_NODELAY on a managed TCP socket (accepted/connected sockets default to on).
extern fn set_nodelay(fd: i64, on: bool) -> bool = "k_net_set_nodelay";

// Enable/disable SO_REUSEPORT on a managed socket (returns false on platforms without SO_REUSEPORT).
extern fn set_reuseport(fd: i64, on: bool) -> bool = "k_net_set_reuseport";

// Accept one connection from listener. timeout_ms < 0 blocks; >= 0 returns 0 on timeout, -1 on error.
extern fn accept(listener: i64, timeout_ms: i32) -> i64 = "k_net_accept";

// Append up to max bytes from socket into out. Returns > 0 bytes read, 0 on EOF, -2 on timeout/would-block, -1 on error.
extern fn read(handle: i64, out: u8[>..]&, max: i64) -> i64 = "k_net_read";

// Non-blocking read of up to max bytes from socket into out. Returns > 0 bytes read, 0 on EOF, -2 on would-block, -1 on error.
extern fn read_some(handle: i64, out: u8[>..]&, max: i64) -> i64 = "k_net_read_some";

// Write bytes to socket. Returns bytes written or -1 on error.
extern fn write(handle: i64, data: const u8[:]) -> i64 = "k_net_write";

// Non-blocking write of one chunk to socket. Returns > 0 bytes written, 0 on would-block, -1 on error.
extern fn write_some(handle: i64, data: const u8[:]) -> i64 = "k_net_write_some";

// Poll handle for readability. Returns 1 if readable/EOF, 0 on timeout, -1 on error.
extern fn poll_read(handle: i64, timeout_ms: i32) -> i32 = "k_net_poll_read";

// Set socket receive/send timeouts in milliseconds (negative leaves unchanged).
extern fn set_timeout(handle: i64, read_ms: i32, write_ms: i32) -> bool = "k_net_set_timeout";

// Half-close the write direction of a socket.
extern fn shutdown_write(handle: i64) -> bool = "k_net_shutdown_write";

// Close a socket or listener handle.
extern fn close(handle: i64) = "k_net_close";

// Abortive close (SO_LINGER {1,0} -> immediate TCP RST to peer).
extern fn close_abort(handle: i64) = "k_net_close_abort";

// DNS resolution: appends resolved IPv4/IPv6 addresses separated by '\n'.
extern fn resolve(host: const u8[:], out: u8[>..]&) -> bool = "k_net_resolve";

// Connect directly to a numeric IP literal (no DNS lookup; immune to DNS rebinding),
// polling `cancel_fd` (managed handle > 0) for immediate cancellation.
extern fn connect_ip(ip: const u8[:], port: i32, timeout_ms: i32, cancel_fd: i64 = 0) -> i64 = "k_net_connect_ip";

// Multi-fd poll: events bit0=POLLIN, bit1=POLLOUT.
// Returns bitmask (1=sock ready, 2=cancel triggered, 4=peer closed/readable), 0=timeout, -1=error.
extern fn poll_multi(sock_h: i64, events: i32, cancel_h: i64, peer_h: i64, timeout_ms: i32) -> i32 = "k_net_poll_multi";

// Preferred outbound IPv4 address (or 127.0.0.1 fallback).
extern fn outbound_ip(out: u8[>..]&) -> bool = "k_net_outbound_ip";

// Raw OS socket primitives for C-ABI networking providers.
extern fn raw_valid(raw: u64) -> bool = "k_net_raw_valid";
extern fn raw_open(raw: u64) -> bool = "k_net_raw_open";
extern fn raw_close(raw: u64) = "k_net_raw_close";
extern fn raw_shutdown_read(raw: u64) = "k_net_raw_shutdown_read";
extern fn raw_shutdown_write(raw: u64) -> bool = "k_net_raw_shutdown_write";
extern fn raw_set_nonblock(raw: u64, on: bool) -> bool = "k_net_raw_set_nonblock";
extern fn raw_set_nodelay(raw: u64, on: bool) -> bool = "k_net_raw_set_nodelay";
extern fn raw_set_abortive(raw: u64) -> bool = "k_net_raw_set_abortive";
extern fn raw_listen_loopback(port: i32, backlog: i32, out_port: u32&) -> u64 = "k_net_raw_listen_loopback";
extern fn raw_accept(raw_listener: u64, out_retry: i32&) -> u64 = "k_net_raw_accept";
extern fn raw_connect_loopback(port: i32) -> u64 = "k_net_raw_connect_loopback";
extern fn raw_poll(raw: u64, events: i32, timeout_ms: i32, out_eintr: i32&) -> i32 = "k_net_raw_poll";
extern fn raw_recv(raw: u64, dst: u64, cap: i32, peek: bool, out_err: i32&) -> i32 = "k_net_raw_recv";
extern fn raw_send(raw: u64, src: u64, len: i32, out_err: i32&) -> i32 = "k_net_raw_send";
extern fn cancelable_new() -> u64 = "k_net_cancelable_new";
extern fn cancelable_interrupt(cr: u64, raw: u64) = "k_net_cancelable_interrupt";
extern fn cancelable_read(cr: u64, raw: u64, dst: u64, cap: i32, out_err: i32&) -> i32 = "k_net_cancelable_read";
extern fn cancelable_free(cr: u64) = "k_net_cancelable_free";
extern fn raw_errno(kind: i32) -> i32 = "k_net_raw_errno";

// Cancellable async TCP socket handles and operations.
struct AcceptTask { token: u64 }
struct ConnectTask { token: u64 }
struct NetPollTask { token: u64 }

extern fn accept_task_open(listener: i64, timeout_ms: i32) -> own AcceptTask = "k_net_accept_task_open";
extern fn accept_task_discard(task: own AcceptTask) = "k_net_accept_task_discard";
extern fn connect_tcp_task_open(host: const u8[:], port: i32, timeout_ms: i32) -> own ConnectTask = "k_net_connect_tcp_task_open";
extern fn connect_tcp_task_discard(task: own ConnectTask) = "k_net_connect_tcp_task_discard";
extern fn poll_task_open(handle: i64, events: i32, timeout_ms: i32) -> own NetPollTask = "k_net_poll_task_open";
extern fn poll_task_discard(task: own NetPollTask) = "k_net_poll_task_discard";
extern fn last_error() -> i32 = "k_net_last_error";

// Cancellable async accept. Returns > 0 socket handle, 0 on timeout, -1 on error.
async fn accept_async(listener: i64, timeout_ms: i32) -> i64 {
    return await native_task<i64>(accept_task_open(listener, timeout_ms));
}

// Cancellable async TCP connect. timeout_ms <= 0 waits for OS default. Returns > 0 or -1.
async fn connect_tcp_async(host: const u8[:], port: i32, timeout_ms: i32) -> i64 {
    return await native_task<i64>(connect_tcp_task_open(host, port, timeout_ms));
}

// Cancellable async readiness waits: 1 ready/EOF, 0 timeout, -1 error.
async fn wait_readable_async(handle: i64, timeout_ms: i32) -> i32 {
    return await native_task<i32>(poll_task_open(handle, 1, timeout_ms));
}

async fn wait_writable_async(handle: i64, timeout_ms: i32) -> i32 {
    return await native_task<i32>(poll_task_open(handle, 2, timeout_ms));
}

fn deadline_wait_ms(deadline: i64, timeout_ms: i32) -> i32 {
    if timeout_ms <= 0 { return timeout_ms; }
    let rem_ns = deadline - clock_ns();
    if rem_ns <= 0 { return 0; }
    let rem_ms = (rem_ns + 999999) / 1000000;
    return if rem_ms > 2147483647 { 2147483647 } else { rem_ms as! i32 };
}

async fn wait_io_step(fd: i64, writable: bool, deadline: i64, timeout_ms: i32) -> i32 {
    let wait_ms = deadline_wait_ms(deadline, timeout_ms);
    if timeout_ms > 0 && wait_ms == 0 { return 0; }
    return if writable { await wait_writable_async(fd, wait_ms) } else { await wait_readable_async(fd, wait_ms) };
}

// Cancellable async read into out. Returns > 0 bytes read, 0 on EOF, -2 on timeout, -1 on error.
async fn read_async(handle: i64, out: u8[>..]&, max: i64, timeout_ms: i32) -> i64 {
    if handle <= 0 || max < 0 { return -1; }
    if max == 0 { return 0; }
    // Non-blocking fast path: avoid reactor registration when data/EOF is already buffered.
    let n0 = read_some(handle, out, max);
    if n0 != -2 { return n0; }
    if timeout_ms == 0 { return -2; }
    let deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    loop {
        let ready = await wait_io_step(handle, false, deadline, timeout_ms);
        if ready == 0 { return -2; }
        if ready < 0 { return -1; }
        let n = read_some(handle, out, max);
        if n != -2 { return n; }
    }
}

// Cancellable async write of data. Returns total bytes written, -2 on timeout before any byte, -1 on error.
async fn write_async(handle: i64, data: const u8[:], timeout_ms: i32) -> i64 {
    if handle <= 0 { return -1; }
    if data.len == 0 { return 0; }
    var off: i64 = 0;
    // Non-blocking fast path: TCP send buffers are usually writable immediately.
    while off < data.len {
        let w0 = write_some(handle, data[off..]);
        if w0 > 0 { off += w0; continue; }
        if w0 < 0 { return if off > 0 { off } else { -1 }; }
        break;
    }
    if off == data.len { return off; }
    if timeout_ms == 0 { return if off > 0 { off } else { -2 }; }
    let deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    while off < data.len {
        let wait_ms = deadline_wait_ms(deadline, timeout_ms);
        if timeout_ms > 0 && wait_ms == 0 { return if off > 0 { off } else { -2 }; }
        let ready = await wait_writable_async(handle, wait_ms);
        if ready == 0 { return if off > 0 { off } else { -2 }; }
        if ready < 0 { return if off > 0 { off } else { -1 }; }
        let w = write_some(handle, data[off..]);
        if w < 0 { return if off > 0 { off } else { -1 }; }
        off += w;
    }
    return off;
}

// Write the entire slice to handle; returns false if writing fails early.
fn write_all(handle: i64, data: const u8[:]) -> bool {
    if handle <= 0 { return false; }
    var off = 0;
    while off < data.len {
        let w = write(handle, data[off..]);
        if w <= 0 { return false; }
        off += w;
    }
    return true;
}

// Cancellable async write of the entire slice to fd within timeout_ms.
async fn write_all_async(fd: i64, data: const u8[:], timeout_ms: i32) -> bool {
    if fd <= 0 { return false; }
    if data.len == 0 { return true; }
    return await write_async(fd, data, timeout_ms) == data.len;
}

// Cancellable async UDP datagram receive. Returns >= 0 bytes, -2 timeout, -1 error.
async fn recvfrom_async(fd: i64, out: u8[>..]&, max: i64, peer_host: u8[>..]&, peer_port: i32&, timeout_ms: i32) -> i64 {
    if fd <= 0 || max < 0 { return -1; }
    let n0 = recvfrom_some(fd, out, max, peer_host, peer_port);
    if n0 != -2 { return n0; }
    if timeout_ms == 0 { return -2; }
    let deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    loop {
        let ready = await wait_io_step(fd, false, deadline, timeout_ms);
        if ready == 0 { return -2; }
        if ready < 0 { return -1; }
        let n = recvfrom_some(fd, out, max, peer_host, peer_port);
        if n != -2 { return n; }
    }
}

// Cancellable async UDP datagram send. Returns >= 0 bytes sent, -2 timeout, -1 error.
async fn sendto_async(fd: i64, data: const u8[:], host: const u8[:], port: i32, timeout_ms: i32 = -1) -> i64 {
    if fd <= 0 || port < 0 || port > 65535 { return -1; }
    let w0 = sendto_some(fd, data, host, port);
    if w0 != -2 { return w0; }
    if timeout_ms == 0 { return -2; }
    let deadline = if timeout_ms > 0 { clock_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    loop {
        let ready = await wait_io_step(fd, true, deadline, timeout_ms);
        if ready == 0 { return -2; }
        if ready < 0 { return -1; }
        let w = sendto_some(fd, data, host, port);
        if w != -2 { return w; }
    }
}
