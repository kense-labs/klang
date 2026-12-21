"""Drive a single-process echo server and retain per-request RTT samples."""

import asyncio
import ctypes
import hashlib
import math
from pathlib import Path
import socket
import struct
import sys
import time


if sys.platform == "darwin":
    class MacTaskInfo(ctypes.Structure):
        _fields_ = [
            ("virtual_bytes", ctypes.c_uint64), ("resident_bytes", ctypes.c_uint64),
            ("cpu_times", ctypes.c_uint64 * 4), ("counters", ctypes.c_int32 * 9),
            ("threads", ctypes.c_int32), ("running", ctypes.c_int32), ("priority", ctypes.c_int32),
        ]

    proc_pidinfo = ctypes.CDLL("/usr/lib/libproc.dylib").proc_pidinfo
    proc_pidinfo.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_uint64, ctypes.c_void_p, ctypes.c_int]
    proc_pidinfo.restype = ctypes.c_int
elif sys.platform == "win32":
    from ctypes import wintypes

    class WinProcessEntry(ctypes.Structure):
        _fields_ = [
            ("size", wintypes.DWORD), ("usage", wintypes.DWORD), ("pid", wintypes.DWORD),
            ("heap_id", ctypes.c_size_t), ("module_id", wintypes.DWORD), ("threads", wintypes.DWORD),
            ("parent_pid", wintypes.DWORD), ("priority", wintypes.LONG), ("flags", wintypes.DWORD),
            ("executable", wintypes.WCHAR * 260),
        ]

    class WinMemoryCounters(ctypes.Structure):
        _fields_ = [
            ("size", wintypes.DWORD), ("page_faults", wintypes.DWORD),
            ("peak_working_set", ctypes.c_size_t), ("working_set", ctypes.c_size_t),
            ("pool_and_pagefile", ctypes.c_size_t * 6),
        ]

    kernel32 = ctypes.WinDLL("kernel32")
    kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel32.CloseHandle.restype = wintypes.BOOL
    kernel32.GetProcessHandleCount.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
    kernel32.GetProcessHandleCount.restype = wintypes.BOOL
    kernel32.K32GetProcessMemoryInfo.argtypes = [
        wintypes.HANDLE, ctypes.POINTER(WinMemoryCounters), wintypes.DWORD,
    ]
    kernel32.K32GetProcessMemoryInfo.restype = wintypes.BOOL
    kernel32.CreateToolhelp32Snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
    kernel32.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    for process_entry in (kernel32.Process32FirstW, kernel32.Process32NextW):
        process_entry.argtypes = [wintypes.HANDLE, ctypes.POINTER(WinProcessEntry)]
        process_entry.restype = wintypes.BOOL


def windows_process_resources(pid):
    snapshot = kernel32.CreateToolhelp32Snapshot(0x00000002, 0)  # TH32CS_SNAPPROCESS
    if snapshot == ctypes.c_void_p(-1).value:
        return None
    entry = WinProcessEntry(size=ctypes.sizeof(WinProcessEntry))
    try:
        found = kernel32.Process32FirstW(snapshot, ctypes.byref(entry))
        while found and entry.pid != pid:
            found = kernel32.Process32NextW(snapshot, ctypes.byref(entry))
        if not found:
            return None
    finally:
        kernel32.CloseHandle(snapshot)

    # PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ
    process = kernel32.OpenProcess(0x1010, False, pid)
    if not process:
        return None
    try:
        handles = wintypes.DWORD()
        memory = WinMemoryCounters(size=ctypes.sizeof(WinMemoryCounters))
        if not kernel32.GetProcessHandleCount(process, ctypes.byref(handles)) or not \
                kernel32.K32GetProcessMemoryInfo(process, ctypes.byref(memory), memory.size):
            return None
        return {"threads": entry.threads, "handles": handles.value, "rss_bytes": memory.working_set}
    finally:
        kernel32.CloseHandle(process)


def process_resources(pid):
    if sys.platform == "darwin":
        info = MacTaskInfo()
        if proc_pidinfo(pid, 4, 0, ctypes.byref(info), ctypes.sizeof(info)) <= 0:
            return None
        fd_bytes = proc_pidinfo(pid, 1, 0, None, 0)
        if fd_bytes <= 0:
            return None
        fd_list = ctypes.create_string_buffer(fd_bytes + 256)
        listed = proc_pidinfo(pid, 1, 0, fd_list, ctypes.sizeof(fd_list))
        if listed <= 0:
            return None
        return {"threads": info.threads, "descriptors": listed // 8, "rss_bytes": info.resident_bytes}
    if sys.platform.startswith("linux"):
        path = Path(f"/proc/{pid}")
        try:
            values = dict(line.split(":", 1) for line in (path / "status").read_text().splitlines())
            return {"threads": int(values["Threads"]), "descriptors": sum(1 for _ in (path / "fd").iterdir()),
                    "rss_bytes": int(values["VmRSS"].split()[0]) * 1024}
        except (OSError, KeyError):
            return None
    if sys.platform == "win32":
        return windows_process_resources(pid)
    return None


def percentile(values, proportion):
    return sorted(values)[math.ceil(len(values) * proportion) - 1]


async def run_echo(argv, env, connections, messages, width, slow, resources):
    started = time.perf_counter_ns()
    server = await asyncio.create_subprocess_exec(
        *map(str, argv), "tcp-echo", str(connections), str(messages), str(width),
        env=env, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
    )
    clients = []
    reaped = False
    try:
        port_text = await asyncio.wait_for(server.stdout.readline(), 10)
        if not port_text.strip().isdigit():
            raise RuntimeError(f"{argv}: missing server port: {port_text!r}")
        port = int(port_text)
        startup_ns = time.perf_counter_ns() - started

        # Open all peers before the timed exchange. A separate diagnostic run
        # samples the server's resources while waiting and while transferring.
        for _ in range(connections):
            clients.append(await asyncio.wait_for(asyncio.open_connection("127.0.0.1", port), 10))
        if resources:
            await asyncio.sleep(0.1)
        resource_samples = []

        async def sample_resources():
            while server.returncode is None:
                snapshot = process_resources(server.pid)
                if snapshot is not None:
                    resource_samples.append(snapshot)
                await asyncio.sleep(0.005)

        async def peer(index, reader, writer):
            body = hashlib.shake_256(f"echo peer {index}".encode()).digest(width - 8)
            if slow:
                writer.get_extra_info("socket").setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 8192)
            times = []
            for sequence in range(messages):
                payload = struct.pack("!II", index, sequence) + body
                if slow:
                    writer.transport.pause_reading()
                start = time.perf_counter_ns()
                writer.write(payload)
                await writer.drain()
                if slow:
                    await asyncio.sleep(0.001)
                    writer.transport.resume_reading()
                received = await reader.readexactly(width)
                assert received == payload, (index, sequence, len(received))
                times.append(time.perf_counter_ns() - start)
            return times

        observer = asyncio.create_task(sample_resources()) if resources else None
        try:
            begin = time.perf_counter_ns()
            groups = await asyncio.wait_for(asyncio.gather(
                *(peer(index, *client) for index, client in enumerate(clients))), 50)
            elapsed = time.perf_counter_ns() - begin
            stdout, stderr = await asyncio.wait_for(server.communicate(), 5)
            reaped = True
            if server.returncode or stdout.strip() != str(connections * messages).encode():
                raise RuntimeError(f"{argv}: echo server exited {server.returncode}: {stdout!r} {stderr!r}")
        finally:
            if observer:
                observer.cancel()
                await asyncio.gather(observer, return_exceptions=True)

        times = [value for group in groups for value in group]
        row = {"elapsed_ms": elapsed / 1e6, "startup_ms": startup_ns / 1e6,
               "p95_us": percentile(times, 0.95) / 1000, "p99_us": percentile(times, 0.99) / 1000,
               "throughput_mib_s": 2 * width * len(times) * 1e9 / elapsed / (1 << 20), "rtt_ns": times}
        if resources:
            row["resource_samples"] = resource_samples
            row["peak_resources"] = {key: max(sample[key] for sample in resource_samples)
                                     for key in resource_samples[0]} if resource_samples else {}
        return row
    finally:
        for _, writer in clients:
            writer.close()
        if server.returncode is None:
            try:
                server.kill()
            except ProcessLookupError:
                pass
        if not reaped:
            await server.communicate()
        await asyncio.gather(*(writer.wait_closed() for _, writer in clients), return_exceptions=True)


def measure(argv, env, connections, messages, width, slow=False, resources=False):
    return asyncio.run(run_echo(argv, env, connections, messages, width, slow, resources))
