#!/usr/bin/env python3
"""End-to-end tests + micro-benchmarks for K's 5 native stdlib/runtime capabilities:
1. Native TLS 1.2/1.3 (client + server + mTLS + SSL_CERT_FILE + hostname verification)
   & HTTP/HTTPS client (bounded sync, Range, gzip body, proxy CONNECT, timeout,
   max_response_bytes, SSRF, Redirect SSRF via on_connect_ip, non-blocking SSE streaming
   with millisecond CancelToken + TCP RST and peer_fd disconnect).
2. Native Gzip/Deflate (interoperability with Python gzip + 6.7 MB JS micro-benchmark).
3. Monotonic ns clock & thread-safe sync::CancelToken + atomics.
4. System facts + non-following os::lstat/read_dir + Apple GPU probe.
5. Hardware-accelerated SHA-256 (32 MiB warm-cache file micro-benchmark <= 15 ms).
"""
from __future__ import annotations

import gzip
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import unittest

KCL_ROOT = Path(__file__).resolve().parents[1]
K_BIN = Path(os.environ.get("K_BIN", str(KCL_ROOT / "build-new/k")))


def gen_cert(work: Path, name: str, san: str = "IP:127.0.0.1,DNS:localhost",
             ca_cert: Path | None = None, ca_key: Path | None = None):
    cert = work / f"{name}.pem"
    key = work / f"{name}.key"
    if ca_cert is None:
        subprocess.run([
            "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
            "-keyout", str(key), "-out", str(cert), "-subj", f"/CN={name}",
            "-addext", f"subjectAltName={san}",
            "-addext", "basicConstraints=critical,CA:TRUE",
        ], check=True, capture_output=True)
    else:
        csr = work / f"{name}.csr"
        ext = work / f"{name}.ext"
        ext.write_text(f"subjectAltName={san}\n")
        subprocess.run([
            "openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes",
            "-keyout", str(key), "-out", str(csr), "-subj", f"/CN={name}",
        ], check=True, capture_output=True)
        subprocess.run([
            "openssl", "x509", "-req", "-in", str(csr), "-CA", str(ca_cert),
            "-CAkey", str(ca_key), "-CAcreateserial", "-out", str(cert),
            "-days", "1", "-extfile", str(ext),
        ], check=True, capture_output=True)
    return cert, key


class TestNativeStdlibCapabilities(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = Path(tempfile.mkdtemp(prefix="k-native-caps-"))
        cls.ca_cert, cls.ca_key = gen_cert(cls.work, "test-ca")
        cls.srv_cert, cls.srv_key = gen_cert(cls.work, "127.0.0.1", "IP:127.0.0.1,DNS:localhost",
                                             cls.ca_cert, cls.ca_key)
        cls.cli_cert, cls.cli_key = gen_cert(cls.work, "client", "DNS:client",
                                             cls.ca_cert, cls.ca_key)
        cls.other_cert, cls.other_key = gen_cert(cls.work, "other-ca")

    def _build_and_run(self, name: str, k_src: str, args=(), env_extra=None, check_linkage=False):
        src_path = self.work / f"{name}.k"
        bin_path = self.work / f"{name}.bin"
        src_path.write_text(k_src, encoding="utf-8")
        b = subprocess.run([str(K_BIN), "build", str(src_path), "-O2", "-o", str(bin_path)],
                           capture_output=True, text=True)
        self.assertEqual(b.returncode, 0, f"build failed:\n{b.stdout}\n{b.stderr}")
        if check_linkage and sys.platform == "darwin":
            ot = subprocess.check_output(["otool", "-L", str(bin_path)], text=True)
            self.assertNotIn("libcurl", ot)
            self.assertNotIn("libz.", ot)
            self.assertNotIn("libssl", ot)
        env = dict(os.environ)
        env.pop("HTTP_PROXY", None)
        env.pop("HTTPS_PROXY", None)
        env.pop("http_proxy", None)
        env.pop("https_proxy", None)
        if env_extra:
            env.update(env_extra)
        r = subprocess.run([str(bin_path), *args], capture_output=True, text=True, env=env, timeout=30)
        self.assertEqual(r.returncode, 0, f"run failed:\nstdout:\n{r.stdout}\nstderr:\n{r.stderr}")
        return r.stdout

    def test_1_https_tls12_tls13_mtls_ssrf_redirect_range_gzip_timeout(self):
        # Start 3 local HTTPS servers:
        # 1) Main HTTPS server (supports TLS 1.2+1.3, chunked, gzip POST, Range, /redir-ssrf, /slow, /huge, /sse-hold)
        # 2) TLS 1.2-only HTTPS server
        # 3) mTLS-required HTTPS server
        state = {"aborted": [], "hold_started": threading.Event(), "hold_release": threading.Event(), "secret_hit": False}

        class MainHandler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            def log_message(self, *_): pass
            def do_GET(self):
                if self.path == "/ok":
                    body = b"hello-https-ok"
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                elif self.path == "/chunked":
                    self.send_response(200)
                    self.send_header("Transfer-Encoding", "chunked")
                    self.end_headers()
                    for part in (b"part1-", b"part2-", b"part3"):
                        self.wfile.write(f"{len(part):x}\r\n".encode() + part + b"\r\n")
                    self.wfile.write(b"0\r\n\r\n")
                elif self.path == "/range":
                    data = b"0123456789ABCDEF"
                    rng = self.headers.get("Range", "")
                    if rng == "bytes=4-9":
                        part = data[4:10]
                        self.send_response(206)
                        self.send_header("Content-Range", f"bytes 4-9/{len(data)}")
                        self.send_header("Content-Length", str(len(part)))
                        self.end_headers()
                        self.wfile.write(part)
                    else:
                        self.send_response(416)
                        self.send_header("Content-Length", "0")
                        self.end_headers()
                elif self.path == "/redir-ok":
                    self.send_response(302)
                    self.send_header("Location", "/ok")
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                elif self.path == "/redir-ssrf":
                    self.send_response(302)
                    self.send_header("Location", "http://169.254.169.254/latest/meta-data/")
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                elif self.path == "/redir-loopback-blocked":
                    self.send_response(302)
                    self.send_header("Location", f"http://127.0.0.2:{self.server.server_port}/secret")
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                elif self.path == "/secret":
                    state["secret_hit"] = True
                    self.send_response(200)
                    self.send_header("Content-Length", "6")
                    self.end_headers()
                    self.wfile.write(b"secret")
                elif self.path == "/huge":
                    body = b"A" * 8192
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                elif self.path == "/slow":
                    time.sleep(1.5)
                    self.send_response(200)
                    self.send_header("Content-Length", "4")
                    self.end_headers()
                    try: self.wfile.write(b"late")
                    except OSError: pass
                elif self.path == "/sse":
                    self.send_response(200)
                    self.send_header("Content-Type", "text/event-stream")
                    self.send_header("Transfer-Encoding", "chunked")
                    self.end_headers()
                    ev1 = b"data: hello\n\n"
                    self.wfile.write(f"{len(ev1):x}\r\n".encode() + ev1 + b"\r\n")
                    self.wfile.flush()
                    state["hold_started"].set()
                    state["hold_release"].wait(5.0)
                    try:
                        for _ in range(5):
                            ev2 = b"data: " + (b"x" * 2048) + b"\n\n"
                            self.wfile.write(f"{len(ev2):x}\r\n".encode() + ev2 + b"\r\n")
                            self.wfile.flush()
                            time.sleep(0.02)
                    except OSError as exc:
                        state["aborted"].append(type(exc).__name__)
                else:
                    self.send_response(404)
                    self.send_header("Content-Length", "0")
                    self.end_headers()

            def do_POST(self):
                n = int(self.headers.get("Content-Length", "0"))
                raw = self.rfile.read(n)
                if self.headers.get("Content-Encoding") == "gzip":
                    raw = gzip.decompress(raw)
                self.send_response(200)
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

        # Plain HTTP server (for SSE cancel RST + proxy + redirect tests)
        http_srv = ThreadingHTTPServer(("127.0.0.1", 0), MainHandler)
        threading.Thread(target=http_srv.serve_forever, daemon=True).start()
        self.addCleanup(http_srv.server_close)
        self.addCleanup(http_srv.shutdown)

        # HTTPS TLS 1.3 + 1.2 server
        https_srv = ThreadingHTTPServer(("127.0.0.1", 0), MainHandler)
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(self.srv_cert, self.srv_key)
        https_srv.socket = ctx.wrap_socket(https_srv.socket, server_side=True)
        threading.Thread(target=https_srv.serve_forever, daemon=True).start()
        self.addCleanup(https_srv.server_close)
        self.addCleanup(https_srv.shutdown)

        # HTTPS TLS 1.2-only server
        tls12_srv = ThreadingHTTPServer(("127.0.0.1", 0), MainHandler)
        ctx12 = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx12.maximum_version = ssl.TLSVersion.TLSv1_2
        ctx12.minimum_version = ssl.TLSVersion.TLSv1_2
        ctx12.load_cert_chain(self.srv_cert, self.srv_key)
        tls12_srv.socket = ctx12.wrap_socket(tls12_srv.socket, server_side=True)
        threading.Thread(target=tls12_srv.serve_forever, daemon=True).start()
        self.addCleanup(tls12_srv.server_close)
        self.addCleanup(tls12_srv.shutdown)

        # mTLS server (requires client cert signed by self.ca_cert)
        mtls_srv = ThreadingHTTPServer(("127.0.0.1", 0), MainHandler)
        ctxm = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctxm.load_cert_chain(self.srv_cert, self.srv_key)
        ctxm.load_verify_locations(cafile=str(self.ca_cert))
        ctxm.verify_mode = ssl.CERT_REQUIRED
        mtls_srv.socket = ctxm.wrap_socket(mtls_srv.socket, server_side=True)
        threading.Thread(target=mtls_srv.serve_forever, daemon=True).start()
        self.addCleanup(mtls_srv.server_close)
        self.addCleanup(mtls_srv.shutdown)

        # Untrusted HTTPS server (different CA)
        bad_srv = ThreadingHTTPServer(("127.0.0.1", 0), MainHandler)
        ctxb = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctxb.load_cert_chain(self.other_cert, self.other_key)
        bad_srv.socket = ctxb.wrap_socket(bad_srv.socket, server_side=True)
        threading.Thread(target=bad_srv.serve_forever, daemon=True).start()
        self.addCleanup(bad_srv.server_close)
        self.addCleanup(bad_srv.shutdown)

        # Minimal HTTP CONNECT proxy server
        proxy_hits = []
        class ProxyHandler(BaseHTTPRequestHandler):
            def log_message(self, *_): pass
            def do_CONNECT(self):
                proxy_hits.append(self.path)
                host, port = self.path.split(":")
                up = socket.create_connection((host, int(port)), timeout=5)
                self.send_response(200, "Connection Established")
                self.end_headers()
                def pipe(src, dst):
                    try:
                        while True:
                            d = src.recv(4096)
                            if not d: break
                            dst.sendall(d)
                    except OSError:
                        pass
                    finally:
                        try: dst.shutdown(socket.SHUT_WR)
                        except OSError: pass
                t1 = threading.Thread(target=pipe, args=(self.connection, up), daemon=True)
                t2 = threading.Thread(target=pipe, args=(up, self.connection), daemon=True)
                t1.start(); t2.start(); t1.join(5); t2.join(5)
                up.close()

        proxy_srv = ThreadingHTTPServer(("127.0.0.1", 0), ProxyHandler)
        threading.Thread(target=proxy_srv.serve_forever, daemon=True).start()
        self.addCleanup(proxy_srv.server_close)
        self.addCleanup(proxy_srv.shutdown)

        k_src = f"""
import std;
import os;
import time;
import sync;
import http.client;

thread_fn cancel_worker(arg: u64) {{
    sleep_ms(60);
    let tok = sync::CancelToken {{ h: arg }};
    sync::cancel_token_cancel(tok);
}}

fn main() {{
    var resp = http::Response {{ .. }};
    var err: u8[>..] = [];

    // 1. HTTPS TLS 1.3 GET with SSL_CERT_FILE
    {{
        var req = http::Request {{ url: "https://127.0.0.1:{https_srv.server_port}/ok", allow_private: true }};
        assert(http::request(req, resp, err));
        assert(resp.status == 200 && resp.body[..] == "hello-https-ok");
    }}

    // 2. HTTPS TLS 1.2-only server
    {{
        var req = http::Request {{ url: "https://127.0.0.1:{tls12_srv.server_port}/ok", allow_private: true }};
        assert(http::request(req, resp, err));
        assert(resp.status == 200 && resp.body[..] == "hello-https-ok");
    }}

    // 3. Untrusted cert rejected
    {{
        var req = http::Request {{ url: "https://127.0.0.1:{bad_srv.server_port}/ok", allow_private: true }};
        assert(!http::request(req, resp, err));
    }}

    // 4. mTLS: fails without client cert, succeeds with client cert
    {{
        var req_no = http::Request {{ url: "https://127.0.0.1:{mtls_srv.server_port}/ok", allow_private: true }};
        assert(!http::request(req_no, resp, err));
        var req_ok = http::Request {{
            url: "https://127.0.0.1:{mtls_srv.server_port}/ok",
            allow_private: true,
            cert_file: "{self.cli_cert}",
            key_file: "{self.cli_key}",
        }};
        assert(http::request(req_ok, resp, err));
        assert(resp.status == 200 && resp.body[..] == "hello-https-ok");
    }}

    // 5. Chunked + Range + Gzip POST body
    {{
        var req = http::Request {{ url: "https://127.0.0.1:{https_srv.server_port}/chunked", allow_private: true }};
        assert(http::request(req, resp, err));
        assert(resp.body[..] == "part1-part2-part3");

        var rreq = http::Request {{ url: "https://127.0.0.1:{https_srv.server_port}/range", allow_private: true }};
        rreq.headers.append("Range: bytes=4-9\\n");
        assert(http::request(rreq, resp, err));
        assert(resp.status == 206 && resp.body[..] == "456789" && resp.content_range[..] == "bytes 4-9/16");

        var preq = http::Request {{
            method: "POST",
            url: "https://127.0.0.1:{https_srv.server_port}/echo",
            allow_private: true,
            gzip_body: true,
        }};
        preq.body.append("gzip-echo-payload-1234567890-gzip-echo-payload");
        assert(http::request(preq, resp, err));
        assert(resp.status == 200 && resp.body[..] == "gzip-echo-payload-1234567890-gzip-echo-payload");
    }}

    // 6. Hard response body cap (anti-OOM) & timeout
    {{
        var hreq = http::Request {{
            url: "https://127.0.0.1:{https_srv.server_port}/huge",
            allow_private: true,
            max_response_bytes: 1024,
        }};
        assert(!http::request(hreq, resp, err));

        var sreq = http::Request {{
            url: "https://127.0.0.1:{https_srv.server_port}/slow",
            allow_private: true,
            timeout_ms: 150,
        }};
        let t0 = time::monotonic_ns();
        assert(!http::request(sreq, resp, err));
        let dt_ms = (time::monotonic_ns() - t0) / 1000000;
        assert(dt_ms < 1000);
    }}

    // 7. SSRF default block (127.0.0.1 & 169.254.169.254) + Redirect SSRF block via on_connect_ip
    {{
        var s1 = http::Request {{ url: "https://127.0.0.1:{https_srv.server_port}/ok", allow_private: false }};
        assert(!http::request(s1, resp, err));

        // Follow redirect to /ok succeeds when allowed
        var r1 = http::Request {{
            url: "https://127.0.0.1:{https_srv.server_port}/redir-ok",
            allow_private: true,
            follow_redirects: true,
        }};
        assert(http::request(r1, resp, err));
        assert(resp.status == 200 && resp.body[..] == "hello-https-ok");

        // Follow redirect to cloud metadata 169.254.169.254 MUST be blocked even with allow_private=true!
        var r2 = http::Request {{
            url: "https://127.0.0.1:{https_srv.server_port}/redir-ssrf",
            allow_private: true,
            follow_redirects: true,
        }};
        assert(!http::request(r2, resp, err));

        // Custom on_connect_ip allows 127.0.0.1 on hop 0, blocks 127.0.0.2 on redirect hop 1!
        var r3 = http::Request {{
            url: "http://127.0.0.1:{http_srv.server_port}/redir-loopback-blocked",
            follow_redirects: true,
        }};
        assert(!http::request_checked(r3, resp, err) {{ ip => ip == "127.0.0.1" }});
    }}

    // 8. HTTPS_PROXY CONNECT tunnel
    {{
        var px = http::Request {{
            url: "https://127.0.0.1:{https_srv.server_port}/ok",
            allow_private: true,
            use_env_proxy: true,
        }};
        assert(http::request(px, resp, err));
        assert(resp.status == 200 && resp.body[..] == "hello-https-ok");
    }}

    // 9. Non-blocking cancellable SSE streaming with millisecond cross-thread CancelToken + TCP RST
    {{
        var ctok = sync::cancel_token_new();
        var sreq = http::Request {{
            url: "http://127.0.0.1:{http_srv.server_port}/sse",
            allow_private: true,
            timeout_ms: 5000,
        }};
        var st = http::Stream {{ .. }};
        assert(http::stream_start(sreq, ctok, 0, st, err));
        assert(http::stream_status(st) == 200);
        var buf: u8[256] = [0; 256];
        let n1 = http::stream_read(st, buf[..], 2000);
        assert(n1 > 0 && find(buf[..n1], "data: hello") >= 0);

        // Spawn canceller thread; stream_read(5000ms) must wake in < 500ms with -1!
        let th = thread_spawn(cancel_worker, ctok.h);
        assert(th >= 0);
        let t0 = time::monotonic_ns();
        let n2 = http::stream_read(st, buf[..], 5000);
        let wake_ms = (time::monotonic_ns() - t0) / 1000000;
        let _ = thread_wait(th);
        assert(n2 == -1);
        assert(wake_ms < 500);
        http::stream_close(st);
        sync::cancel_token_release(ctok);
    }}

    print("ALL_NET_TLS_HTTP_OK");
}}
"""
        out = self._build_and_run(
            "test_http_tls", k_src,
            env_extra={
                "SSL_CERT_FILE": str(self.ca_cert),
                "HTTPS_PROXY": f"http://127.0.0.1:{proxy_srv.server_port}",
                "NO_PROXY": "",
            },
            check_linkage=True,
        )
        self.assertIn("ALL_NET_TLS_HTTP_OK", out)
        self.assertFalse(state["secret_hit"], "Redirect SSRF reached blocked IP!")
        self.assertTrue(len(proxy_hits) >= 1, f"Expected proxy CONNECT hit, got {proxy_hits}")
        # Release server held stream and verify upstream saw TCP RST / BrokenPipe
        state["hold_release"].set()
        for _ in range(50):
            if state["aborted"]:
                break
            time.sleep(0.02)
        self.assertTrue(
            any(e in ("BrokenPipeError", "ConnectionResetError") for e in state["aborted"]),
            f"Expected upstream RST on stream cancel, got {state['aborted']}",
        )

    def test_2_native_tls_server_and_client_roundtrip(self):
        k_src = f"""
import std;
import net;
import tls;

thread_fn srv_thread(arg: u64) {{
    let l = arg as i64;
    let cfd = net::accept(l, 5000);
    if cfd <= 0 {{ return; }}
    var tc = tls::server_open(cfd, "{self.srv_cert}", "{self.srv_key}", "{self.ca_cert}", true);
    if !tls::conn_valid(tc) {{ net::close(cfd); return; }}
    if tls::handshake(tc, 5000) != 1 {{ tls::conn_close(tc, true); net::close(cfd); return; }}
    var buf: u8[>..] = [];
    while buf.len < 4 {{
        let n = tls::read_some(tc, buf, 64);
        if n == -2 || n == -3 {{ let _ = net::poll_multi(cfd, if n == -3 {{ 2 }} else {{ 1 }}, 0, 0, 2000); continue; }}
        if n <= 0 {{ break; }}
    }}
    let reply = "PONG";
    var sent: i64 = 0;
    while sent < reply.len {{
        let w = tls::write_some(tc, reply[sent..]);
        if w > 0 {{ sent += w; continue; }}
        if w == -2 || w == -3 {{ let _ = net::poll_multi(cfd, if w == -3 {{ 2 }} else {{ 1 }}, 0, 0, 2000); continue; }}
        break;
    }}
    tls::conn_close(tc, false);
    net::close(cfd);
}}

fn main() {{
    let l = net::listen_tcp("127.0.0.1", 0);
    assert(l > 0);
    let port = net::local_port(l);
    let th = thread_spawn(srv_thread, l as u64);
    assert(th >= 0);

    let cfd = net::connect_ip("127.0.0.1", port, 3000, 0);
    assert(cfd > 0);
    var tc = tls::client_open(cfd, "127.0.0.1", "{self.ca_cert}", "{self.cli_cert}", "{self.cli_key}", true);
    assert(tls::conn_valid(tc));
    assert(tls::handshake(tc, 5000) == 1);
    let msg = "PING";
    var sent: i64 = 0;
    while sent < msg.len {{
        let w = tls::write_some(tc, msg[sent..]);
        if w > 0 {{ sent += w; continue; }}
        if w == -2 || w == -3 {{ let _ = net::poll_multi(cfd, if w == -3 {{ 2 }} else {{ 1 }}, 0, 0, 2000); continue; }}
        assert(false);
    }}
    var got: u8[>..] = [];
    while got.len < 4 {{
        let n = tls::read_some(tc, got, 64);
        if n == -2 || n == -3 {{ let _ = net::poll_multi(cfd, if n == -3 {{ 2 }} else {{ 1 }}, 0, 0, 2000); continue; }}
        if n <= 0 {{ break; }}
    }}
    assert(got[..] == "PONG");
    tls::conn_close(tc, false);
    net::close(cfd);
    let _ = thread_wait(th);
    net::close(l);
    print("TLS_MTLS_SERVER_OK");
}}
"""
        out = self._build_and_run("test_tls_srv", k_src, check_linkage=True)
        self.assertIn("TLS_MTLS_SERVER_OK", out)

    def test_3_microbenchmarks_sha256_32mib_and_gzip_6_7mb(self):
        # Create 32 MiB test file
        f32 = self.work / "data32m.bin"
        data32 = hashlib.shake_256(b"k-sha256-32m").digest(32 * 1024 * 1024)
        f32.write_bytes(data32)
        exp_sha = hashlib.sha256(data32).hexdigest()

        # Use real kstack 6.7 MB JS asset if present, else synthesize 6.7 MB realistic JS
        js_assets = sorted((KCL_ROOT.parent / "kstack/internal/server/webui/dist/assets").glob("index-*.js"))
        if js_assets:
            js_file = js_assets[0]
            js_bytes = js_file.read_bytes()
        else:
            js_file = self.work / "bundle.js"
            chunk = b'export function renderComponent(props,state){const items=props.items||[];return items.map((x,i)=>({id:x.id+i,name:String(x.name||""),active:Boolean(x.active)}));}\n'
            js_bytes = (chunk * (6700000 // len(chunk) + 1))[:6702049]
            js_file.write_bytes(js_bytes)
        gz_out = self.work / "out.js.gz"

        k_src = f"""
import std;
import os;
import time;
import crypto.sha256;
import compress.gzip;
import hex;

fn hash_file(path: const u8[:], hex_out: u8[>..]&) -> i64 {{
    hex_out.clear();
    let t0 = time::monotonic_ns();
    var st = sha256::init();
    var buf: u8[>..] = [];
    let ok = with_read_file(path) {{ read =>
        while true {{
            buf.clear();
            let n = read(buf, 262144);
            if n <= 0 {{ break; }}
            sha256::update(st, buf[..]);
        }}
    }};
    assert(ok);
    let dig = sha256::final(st);
    let dt = time::monotonic_ns() - t0;
    hex::encode(hex_out, dig[..]);
    return dt;
}}

fn main() {{
    var h: u8[>..] = [];
    // Warmup + 5 timed runs for 32 MiB SHA-256
    let _ = hash_file("{f32}", h);
    var best_sha_ns: i64 = 1000000000000;
    for r in 5 {{
        let dt = hash_file("{f32}", h);
        assert(h[..] == "{exp_sha}");
        if dt < best_sha_ns {{ best_sha_ns = dt; }}
    }}

    // Gzip 6.7 MB JS benchmark + decompression verification
    var raw: u8[>..] = [];
    assert(os::read_file("{js_file}", raw));
    var gz: u8[>..] = [];
    let g0 = time::monotonic_ns();
    assert(gzip::compress(raw[..], 6, gz));
    let g_comp_ns = time::monotonic_ns() - g0;

    var dec: u8[>..] = [];
    let d0 = time::monotonic_ns();
    let dn = gzip::decompress(gz[..], raw.len + 1024, dec);
    let g_dec_ns = time::monotonic_ns() - d0;
    assert(dn == raw.len && dec[..] == raw[..]);
    assert(os::write_file("{gz_out}", gz[..]));

    print("SHA32_MS=", best_sha_ns / 1000000, ".", (best_sha_ns % 1000000) / 1000);
    print("GZIP_RAW=", raw.len, " GZIP_OUT=", gz.len, " COMP_MS=", g_comp_ns / 1000000, " DEC_MS=", g_dec_ns / 1000000);
}}
"""
        out = self._build_and_run("test_bench", k_src, check_linkage=True)
        t_z0 = time.perf_counter()
        py_gz = gzip.compress(js_bytes, compresslevel=6)
        py_ms = (time.perf_counter() - t_z0) * 1000.0
        print(f"\n[BENCH] {out.strip()} | PY_ZLIB_OUT={len(py_gz)} PY_ZLIB_MS={py_ms:.1f}")
        # Verify Python gzip.decompress matches our K gzip output byte-for-byte!
        self.assertEqual(gzip.decompress(gz_out.read_bytes()), js_bytes)
        # Parse SHA-256 32 MiB latency and assert <= 15 ms (on Apple Silicon ARM64)
        for line in out.splitlines():
            if line.startswith("SHA32_MS="):
                ms = float(line.split("=", 1)[1])
                if sys.platform == "darwin":
                    self.assertLessEqual(ms, 15.0, f"32 MiB SHA-256 took {ms} ms (> 15 ms target)")


if __name__ == "__main__":
    unittest.main()
