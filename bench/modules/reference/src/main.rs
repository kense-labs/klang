use sha2::{Digest, Sha256};
use std::fs;
use std::path::Path;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::mpsc;

mod channel_contention;
mod serialization;

unsafe extern "C" {
    fn perf_mix(state: i64, sample: i64) -> i64;
    fn tree_sitter_klang() -> tree_sitter::Language;
}

#[cfg(feature = "native-packages")]
unsafe extern "C" {
    fn perf_gpu_open();
    fn perf_gpu_frame(frame: i64) -> i64;
    fn perf_gpu_close();
    fn perf_physics_open();
    fn perf_physics_step();
    fn perf_physics_close() -> i64;
    fn perf_ui_open();
    fn perf_ui_frame(frame: i64) -> i64;
    fn perf_ui_close();
    fn perf_audio_open();
    fn perf_audio_block() -> i64;
    fn perf_audio_close();
}

async fn channel_run(n: i64, fast: bool, capacity: usize, separate_tasks: bool) -> i64 {
    let (sender, mut receiver) = mpsc::channel(capacity);
    let producer = async move {
        for i in 0..n {
            if fast {
                match sender.try_send(i) {
                    Ok(()) => continue,
                    Err(mpsc::error::TrySendError::Full(value)) => {
                        sender.send(value).await.unwrap()
                    }
                    Err(mpsc::error::TrySendError::Closed(_)) => panic!("channel closed early"),
                }
            } else {
                sender.send(i).await.unwrap();
            }
        }
    };
    let consumer = async move {
        let mut total = 0;
        loop {
            if fast {
                match receiver.try_recv() {
                    Ok(value) => {
                        total += value;
                        continue;
                    }
                    Err(mpsc::error::TryRecvError::Disconnected) => break,
                    Err(mpsc::error::TryRecvError::Empty) => (),
                }
            }
            let Some(value) = receiver.recv().await else {
                break;
            };
            total += value;
        }
        total
    };
    if separate_tasks {
        let producer = tokio::spawn(producer);
        let consumer = tokio::spawn(consumer);
        producer.await.unwrap();
        consumer.await.unwrap()
    } else {
        tokio::join!(producer, consumer).1
    }
}

fn thread_channel(n: i64, capacity: usize) -> i64 {
    let (sender, receiver) = crossbeam_channel::bounded(capacity);
    let producer = std::thread::spawn(move || {
        for i in 0..n {
            sender.send(i).unwrap();
        }
    });
    let mut messages = receiver.into_iter();
    let mut total = 0;
    for expected in 0..n {
        let value = messages.next().unwrap();
        assert_eq!(value, expected);
        total += value;
    }
    assert!(messages.next().is_none());
    producer.join().unwrap();
    total
}

fn make_packet(sequence: i64, width: usize) -> (i64, Vec<u8>) {
    let fill = (sequence % 251) as u8;
    let mut data = vec![fill; width + (sequence % 13) as usize];
    data[0] = fill ^ 37;
    (sequence, data)
}

fn packet_checksum(sequence: i64, tag: i64, data: &[u8], width: usize) -> i64 {
    let fill = (sequence % 251) as u8;
    assert_eq!(tag, sequence);
    assert_eq!(data.len(), width + (sequence % 13) as usize);
    assert_eq!(data[0], fill ^ 37);
    let mut checksum = i64::from(data[0]);
    for &byte in &data[1..] {
        assert_eq!(byte, fill);
        checksum += i64::from(byte);
    }
    checksum
}

fn thread_packets(n: i64, capacity: usize, width: usize) -> i64 {
    let (sender, receiver) = crossbeam_channel::bounded(capacity);
    let producer = std::thread::spawn(move || {
        for sequence in 0..n {
            sender.send(make_packet(sequence, width)).unwrap();
        }
    });
    let mut messages = receiver.into_iter();
    let mut checksum = 0;
    for sequence in 0..n {
        let (tag, data) = messages.next().unwrap();
        checksum += packet_checksum(sequence, tag, &data, width);
    }
    assert!(messages.next().is_none());
    producer.join().unwrap();
    checksum
}

async fn packet_channel(n: i64, capacity: usize, width: usize, separate_tasks: bool) -> i64 {
    let (sender, mut receiver) = mpsc::channel(capacity);
    let producer = async move {
        for sequence in 0..n {
            sender.send(make_packet(sequence, width)).await.unwrap();
        }
    };
    let consumer = async move {
        let mut checksum = 0i64;
        let mut sequence = 0;
        while let Some((tag, data)) = receiver.recv().await {
            checksum += packet_checksum(sequence, tag, &data, width);
            sequence += 1;
        }
        assert_eq!(sequence, n);
        checksum
    };
    if separate_tasks {
        let producer = tokio::spawn(producer);
        let consumer = tokio::spawn(consumer);
        producer.await.unwrap();
        consumer.await.unwrap()
    } else {
        tokio::join!(producer, consumer).1
    }
}

async fn tcp_run(n: i64, write_size: usize, read_size: usize) -> i64 {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let address = listener.local_addr().unwrap();
    let producer = async move {
        let mut socket = TcpStream::connect(address).await.unwrap();
        let data = vec![90; write_size];
        for _ in 0..n {
            socket.write_all(&data).await.unwrap();
        }
    };
    let consumer = async move {
        let (mut socket, _) = listener.accept().await.unwrap();
        let mut data = vec![0; read_size];
        let mut total = 0;
        loop {
            let count = socket.read(&mut data).await.unwrap();
            if count == 0 {
                return total;
            }
            total += data[..count]
                .iter()
                .map(|&byte| i64::from(byte))
                .sum::<i64>();
        }
    };
    tokio::join!(producer, consumer).1
}

async fn echo_connection(mut socket: TcpStream, messages: i64, width: usize) -> i64 {
    let mut payload = vec![0; width];
    for _ in 0..messages {
        socket.read_exact(&mut payload).await.unwrap();
        socket.write_all(&payload).await.unwrap();
    }
    messages
}

async fn echo_server(connections: i64, messages: i64, width: usize) -> i64 {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    println!("{}", listener.local_addr().unwrap().port());
    if connections == 1 {
        return echo_connection(listener.accept().await.unwrap().0, messages, width).await;
    }
    let mut sessions = tokio::task::JoinSet::new();
    for _ in 0..connections {
        let socket = listener.accept().await.unwrap().0;
        sessions.spawn(echo_connection(socket, messages, width));
    }
    let mut total = 0;
    while let Some(done) = sessions.join_next().await {
        total += done.unwrap();
    }
    total
}

#[cfg(feature = "native-packages")]
fn audio_rust(blocks: i64) -> i64 {
    let pcm: Vec<f32> = (0..4096).map(|i| (i % 31) as f32 / 64.0).collect();
    let mut cursors = [0usize; 32];
    let mut buffer = [0.0_f32; 1024];
    let mut checksum = 0;
    for _ in 0..blocks {
        buffer.fill(0.0);
        for cursor in &mut cursors {
            // A block divides the source exactly, so wrap once per voice.
            for (sample, &src) in buffer.iter_mut().zip(&pcm[*cursor..][..1024]) {
                *sample += src * 0.03125;
            }
            *cursor = (*cursor + 1024) % pcm.len();
        }
        for sample in buffer {
            checksum += (sample.clamp(-1.0, 1.0) * 64.0) as i64 * 2;
        }
    }
    checksum
}

fn grammar(file: &Path, n: usize, k: bool) {
    let input = fs::read(file).unwrap();
    let language = if k {
        // Both generated grammars execute inside the same Tree-sitter runtime.
        unsafe { tree_sitter_klang() }
    } else {
        tree_sitter_rust::LANGUAGE.into()
    };
    let mut parser = tree_sitter::Parser::new();
    parser.set_language(&language).unwrap();
    for _ in 0..n {
        let tree = parser.parse(&input, None).unwrap();
        assert!(!tree.root_node().has_error());
        assert_eq!(tree.root_node().end_byte(), input.len());
    }
    println!("{n}");
}

fn graph(file: &Path) {
    // Validate a linear dependency DAG and hash all artifacts and declared inputs.
    // This reference implements the app benchmark's V2 catalog subset.
    let manifest: serde_json::Value = serde_json::from_slice(&fs::read(file).unwrap()).unwrap();
    assert_eq!(manifest["version"], 2);
    let nodes = manifest["providers"].as_object().unwrap();
    let selected = manifest["selections"].as_object().unwrap();
    assert_eq!(selected.len(), nodes.len());
    let file_root = file.parent().unwrap();
    let mut visited = std::collections::HashSet::new();
    let mut order = Vec::new();
    let mut service = "s0";
    loop {
        assert!(visited.insert(service));
        let provider = selected[service].as_str().unwrap();
        let node = &nodes[provider];
        assert_eq!(node["service"], service);
        assert_eq!(node["version"], 1);
        order.push(service);
        let artifact = fs::read(file_root.join(node["library"].as_str().unwrap())).unwrap();
        println!("{service} {:x}", Sha256::digest(artifact));
        if let Some((next, requirement)) =
            node["requires"].as_object().and_then(|r| r.iter().next())
        {
            assert_eq!(requirement["minVersion"], 1);
            assert_eq!(requirement["maxVersion"], 1);
            service = next;
        } else {
            break;
        }
    }
    assert_eq!(visited.len(), nodes.len());
    order.reverse();
    println!("{}", order.join(","));
}

async fn task_bytes_run(n: i64, width: usize, reuse: bool) -> i64 {
    async fn owned_bytes(mut out: Vec<u8>, length: usize, value: u8) -> Vec<u8> {
        out.clear();
        out.resize(length, value);
        out[0] = value ^ 91;
        out
    }

    let mut sum = 0;
    let mut spare = Vec::new();
    for i in 0..n {
        let data = owned_bytes(std::mem::take(&mut spare), width + (i % 113) as usize,
                               (i % 251) as u8).await;
        sum += std::hint::black_box(data.as_slice()).iter().map(|&byte| i64::from(byte)).sum::<i64>();
        if reuse {
            spare = data;
        }
    }
    sum
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mode = args[1].as_str();
    if mode == "cordis" {
        graph(Path::new(&args[2]));
        return;
    }
    if matches!(mode, "grammar-k" | "grammar-rust") {
        grammar(
            Path::new(&args[2]),
            args[3].parse().unwrap(),
            mode == "grammar-k",
        );
        return;
    }
    let n: i64 = args[2].parse().unwrap();
    let value = match mode {
        "channel-contention-shared" | "channel-contention-isolated" => channel_contention::run(
            mode == "channel-contention-shared",
            n.try_into().unwrap(),
            args[3].parse().unwrap(),
            args[4].parse().unwrap(),
        ),
        "serialize-fixed" | "serialize-varint" => serialization::decode_frames(
            mode == "serialize-varint",
            n.try_into().unwrap(),
            args[3].parse().unwrap(),
            args[4].parse().unwrap(),
            &args[5],
        ),
        "tcp-echo" => tokio::runtime::Builder::new_current_thread()
            .enable_io()
            .build()
            .unwrap()
            .block_on(echo_server(n, args[3].parse().unwrap(), args[4].parse().unwrap())),
        "channel" | "channel-fast" | "channel-spawn" | "channel-fast-spawn" | "tcp" | "tcp4" => {
            let mut builder = tokio::runtime::Builder::new_current_thread();
            let runtime = builder.enable_io().build().unwrap();
            if mode.starts_with("tcp") {
                let write_size = args.get(3).map_or(4096, |x| x.parse().unwrap());
                let read_size = args.get(4).map_or(16384, |x| x.parse().unwrap());
                if mode == "tcp" {
                    runtime.block_on(tcp_run(n, write_size, read_size))
                } else {
                    runtime.block_on(async {
                        let (a, b, c, d) = tokio::join!(
                            tcp_run(n, write_size, read_size),
                            tcp_run(n, write_size, read_size),
                            tcp_run(n, write_size, read_size),
                            tcp_run(n, write_size, read_size),
                        );
                        a + b + c + d
                    })
                }
            } else {
                let capacity = args.get(3).map_or(64, |x| x.parse().unwrap());
                runtime.block_on(channel_run(
                    n,
                    mode.starts_with("channel-fast"),
                    capacity,
                    mode.ends_with("-spawn"),
                ))
            }
        }
        "channel-thread" => thread_channel(n, args.get(3).map_or(64, |x| x.parse().unwrap())),
        "channel-thread-packets" => thread_packets(n, args[3].parse().unwrap(), args[4].parse().unwrap()),
        "channel-packets" | "channel-packets-spawn" => tokio::runtime::Builder::new_current_thread()
            .build()
            .unwrap()
            .block_on(packet_channel(n, args[3].parse().unwrap(), args[4].parse().unwrap(), mode.ends_with("-spawn"))),
        "task-bytes" | "task-bytes-reuse" => tokio::runtime::Builder::new_current_thread()
            .build().unwrap().block_on(task_bytes_run(n, args[3].parse().unwrap(), mode.ends_with("-reuse"))),
        "ffi" => (0..n).fold(0, |acc, i| unsafe { perf_mix(acc, i) }),
        #[cfg(feature = "native-packages")]
        "audio-rust" => audio_rust(n),
        #[cfg(feature = "native-packages")]
        "audio" => unsafe {
            perf_audio_open();
            let sum = (0..n).map(|_| perf_audio_block()).sum();
            perf_audio_close();
            sum
        },
        #[cfg(feature = "native-packages")]
        "gpu" => unsafe {
            perf_gpu_open();
            let sum = (0..n).map(|frame| perf_gpu_frame(frame)).sum();
            perf_gpu_close();
            sum
        },
        #[cfg(feature = "native-packages")]
        "physics" => unsafe {
            perf_physics_open();
            for _ in 0..n {
                perf_physics_step();
            }
            perf_physics_close()
        },
        #[cfg(feature = "native-packages")]
        "ui" => unsafe {
            perf_ui_open();
            let sum = (0..n).map(|frame| perf_ui_frame(frame)).sum();
            perf_ui_close();
            sum
        },
        _ => panic!("unknown workload {mode}"),
    };
    println!("{value}");
}
