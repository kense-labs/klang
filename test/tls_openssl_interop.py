#!/usr/bin/env python3
"""GA-2 Cross-Implementation TLS 1.3 + X.509 + OCSP OpenSSL Interop Test.

Verifies K's pure-K TLS 1.3 (`stdlib/tls.k`), X.509v3 (`stdlib/crypto/x509.k`),
and RFC 6960 OCSP (`stdlib/crypto/ocsp.k`) directly against the system `openssl` CLI:
1. OpenSSL generates an ECDSA P-256 CA + leaf cert; K's pure-K `crypto.x509`
   parses both PEMs, verifies hostname SAN matching, and cryptographically
   verifies the leaf's ECDSA P-256 signature against the CA public key.
2. K's pure-K `crypto.ocsp::encode_request` emits a DER OCSPRequest that real
   `openssl ocsp -reqin <der> -text` parses cleanly with SHA-256 + matching serial;
   `openssl asn1parse -inform DER` validates both request & BasicOCSPResponse.
3. K's pure-K RFC 8446 TLS 1.3 client (`tls::client_handshake` + `tls::send` +
   `tls::receive`) completes full encrypted HTTP/1.1 exchanges against a live
   `openssl s_server -tls1_3 -www` over loopback TCP for BOTH cipher suites
   (`TLS_AES_128_GCM_SHA256` and `TLS_CHACHA20_POLY1305_SHA256`).
"""
from __future__ import annotations

import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time

REPO = Path(__file__).resolve().parents[1]


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def run_cmd(cmd: list[str], **kwargs) -> subprocess.CompletedProcess:
    res = subprocess.run(cmd, capture_output=True, text=True, **kwargs)
    if res.returncode != 0:
        raise RuntimeError(
            f"command failed ({res.returncode}): {' '.join(cmd)}\n"
            f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}"
        )
    return res


def wait_port(port: int, timeout: float = 5.0) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                return
        except OSError:
            time.sleep(0.05)
    raise RuntimeError(f"openssl s_server did not open port {port} in {timeout}s")


def find_openssl() -> tuple[str | None, bool]:
    """Return (openssl_path, is_openssl3_or_modern)."""
    for cand in [
        "/opt/homebrew/opt/openssl@3/bin/openssl",
        "/usr/local/opt/openssl@3/bin/openssl",
        shutil.which("openssl"),
    ]:
        if cand and Path(cand).is_file():
            ver = subprocess.run([cand, "version"], capture_output=True, text=True).stdout
            is_libressl = "LibreSSL" in ver
            return cand, not is_libressl
    return None, False


def main() -> int:
    k_bin = Path(sys.argv[1]) if len(sys.argv) > 1 else REPO / "build/k"
    if not k_bin.is_file():
        print(f"error: k binary not found: {k_bin}", file=sys.stderr)
        return 2
    openssl, is_modern_openssl = find_openssl()
    if not openssl:
        print("skip: openssl CLI not found in PATH")
        return 0

    with tempfile.TemporaryDirectory(prefix="k-tls-openssl-interop-") as tmp:
        work = Path(tmp)
        ca_key = work / "ca.key"
        ca_pem = work / "ca.pem"
        ca_der = work / "ca.der"
        srv_key = work / "srv.key"
        srv_csr = work / "srv.csr"
        srv_ext = work / "srv.ext"
        srv_pem = work / "srv.pem"

        # 1. Generate ECDSA P-256 CA + localhost leaf cert with SAN
        run_cmd([openssl, "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", str(ca_key)])
        run_cmd([
            openssl, "req", "-x509", "-new", "-key", str(ca_key), "-sha256", "-days", "2",
            "-out", str(ca_pem), "-subj", "/CN=K-Interop-CA",
            "-addext", "basicConstraints=critical,CA:TRUE",
            "-addext", "keyUsage=critical,keyCertSign,cRLSign",
        ])
        run_cmd([openssl, "x509", "-in", str(ca_pem), "-outform", "DER", "-out", str(ca_der)])

        run_cmd([openssl, "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", str(srv_key)])
        run_cmd([
            openssl, "req", "-new", "-key", str(srv_key), "-out", str(srv_csr),
            "-subj", "/CN=localhost",
        ])
        srv_ext.write_text(
            "subjectAltName=DNS:localhost,IP:127.0.0.1\n"
            "basicConstraints=critical,CA:FALSE\n"
            "keyUsage=critical,digitalSignature\n"
            "extendedKeyUsage=serverAuth\n",
            encoding="utf-8",
        )
        run_cmd([
            openssl, "x509", "-req", "-in", str(srv_csr), "-CA", str(ca_pem), "-CAkey", str(ca_key),
            "-CAcreateserial", "-out", str(srv_pem), "-days", "2", "-sha256",
            "-extfile", str(srv_ext),
        ])

        # 2. Test pure-K x509 + ocsp DER interop against OpenSSL CLI
        ocsp_req_der = work / "req.der"
        ocsp_resp_der = work / "resp.der"
        pki_k = work / "pki_interop.k"
        pki_k.write_text(f'''
import std;
import os;
import crypto.x509;
import crypto.ocsp;

fn main() {{
    var ca_pem: u8[>..] = [];
    var srv_pem: u8[>..] = [];
    assert(os::read_file("{ca_pem.as_posix()}", ca_pem));
    assert(os::read_file("{srv_pem.as_posix()}", srv_pem));

    var ca = x509::Certificate {{ .. }};
    var srv = x509::Certificate {{ .. }};
    assert(x509::parse_pem(ca_pem[..], ca));
    assert(x509::parse_pem(srv_pem[..], srv));
    assert(x509::match_hostname(srv, "localhost"));
    assert(!x509::match_hostname(srv, "evil.example"));
    assert(x509::verify_signature(srv, ca));

    var req: u8[>..] = [];
    let serial: u8[4] = [0x11, 0x22, 0x33, 0x44];
    assert(ocsp::encode_request("CN=K-Interop-CA", "issuer-pubkey", serial[..], req));
    assert(os::write_file("{ocsp_req_der.as_posix()}", req[..]));

    var resp: u8[>..] = [];
    assert(ocsp::encode_basic_response(
        ocsp::RESP_SUCCESSFUL, ocsp::CERT_GOOD,
        "CN=K-Interop-CA", "issuer-pubkey", serial[..],
        "20261221000000Z", "20261228000000Z", resp
    ));
    assert(os::write_file("{ocsp_resp_der.as_posix()}", resp[..]));
    print("pki_ocsp_k: ok");
}}
''', encoding="utf-8")
        res = run_cmd([str(k_bin), "run", str(pki_k)], cwd=str(REPO))
        assert "pki_ocsp_k: ok" in res.stdout, res.stdout

        ocsp_txt = run_cmd([openssl, "ocsp", "-reqin", str(ocsp_req_der), "-text", "-noverify"]).stdout
        assert "Hash Algorithm: sha256" in ocsp_txt, ocsp_txt
        assert "Serial Number: 11223344" in ocsp_txt, ocsp_txt
        run_cmd([openssl, "asn1parse", "-inform", "DER", "-in", str(ocsp_req_der)])
        run_cmd([openssl, "asn1parse", "-inform", "DER", "-in", str(ocsp_resp_der)])
        print("interop_x509_ocsp_openssl: ok")

        # 3. Test pure-K RFC 8446 TLS 1.3 client against live `openssl s_server -tls1_3 -www`
        for cipher_name, cipher_hex in [
            ("TLS_AES_128_GCM_SHA256", "0x1301"),
            ("TLS_CHACHA20_POLY1305_SHA256", "0x1303"),
        ]:
            port = find_free_port()
            cmd = [
                openssl, "s_server",
                "-accept", f"127.0.0.1:{port}" if is_modern_openssl else str(port),
                "-cert", str(srv_pem),
                "-key", str(srv_key),
                "-tls1_3",
                "-groups", "X25519",
                "-www",
            ]
            if is_modern_openssl:
                cmd.extend(["-ciphersuites", cipher_name])
            srv_proc = subprocess.Popen(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            )
            try:
                wait_port(port)
                tls_k = work / f"tls_{cipher_name}.k"
                tls_bin = work / f"tls_{cipher_name}.bin"
                tls_k.write_text(f'''
import std;
import os;
import net;
import tls;

fn main() {{
    var ca_der: u8[>..] = [];
    assert(os::read_file("{ca_der.as_posix()}", ca_der));
    let fd = net::connect_tcp("127.0.0.1", {port}, 5000);
    assert(fd > 0);
    var ch = tls::Channel {{ .. }};
    assert(tls::client_handshake(fd, "localhost", ca_der[..], ch, "", "", {cipher_hex}));
    assert(ch.cipher == {cipher_hex});
    assert(tls::send(fd, ch, "GET / HTTP/1.0\\r\\nHost: localhost\\r\\n\\r\\n"));
    var reply: u8[>..] = [];
    assert(tls::receive(fd, ch, reply));
    assert(reply.len > 12 && reply[0..12] == "HTTP/1.0 200");
    tls::reset(ch);
    net::close(fd);
    print("tls13_{cipher_name}: ok");
}}
''', encoding="utf-8")
                run_cmd([str(k_bin), "build", str(tls_k), "-o", str(tls_bin)], cwd=str(REPO))
                out = run_cmd([str(tls_bin)], cwd=str(REPO), timeout=15).stdout
                assert f"tls13_{cipher_name}: ok" in out, out
                print(f"interop_tls13_{cipher_name}_openssl: ok")
            finally:
                srv_proc.terminate()
                try:
                    srv_proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    srv_proc.kill()

    print("ALL OPENSSL INTEROP CHECKS PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
