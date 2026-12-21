use crossbeam_channel::{Receiver, Sender, bounded};
use std::thread;

fn send_batch(ch: Sender<usize>, start: usize, count: usize) {
    for i in 0..count {
        ch.send(start + i).unwrap();
    }
}

fn receive_batch(
    ch: Receiver<usize>,
    results: Sender<Vec<u64>>,
    total: usize,
    mut next: Option<usize>,
) {
    let mut seen = vec![0; total.div_ceil(64)];
    for value in ch {
        assert!(value < total);
        if let Some(expected) = next.as_mut() {
            assert_eq!(value, *expected);
            *expected += 1;
        }
        let word = &mut seen[value / 64];
        let mask = 1 << (value % 64);
        assert_eq!(*word & mask, 0);
        *word |= mask;
    }
    results.send(seen).unwrap();
}

pub fn run(shared: bool, workers: usize, count: usize, capacity: usize) -> i64 {
    let total = workers * count;
    let queue_count = if shared { 1 } else { workers };
    let channels: Vec<_> = (0..queue_count).map(|_| bounded(capacity)).collect();
    let (result_tx, result_rx) = bounded(workers);
    let mut senders = Vec::with_capacity(workers);
    let mut receivers = Vec::with_capacity(workers);
    for worker in 0..workers {
        let (tx, rx) = &channels[if shared { 0 } else { worker }];
        let start = worker * count;
        let ordered = (!shared).then_some(start);
        let sender = tx.clone();
        let receiver = rx.clone();
        let results = result_tx.clone();
        receivers.push(thread::spawn(move || {
            receive_batch(receiver, results, total, ordered);
        }));
        senders.push(thread::spawn(move || send_batch(sender, start, count)));
    }
    for sender in senders {
        sender.join().unwrap();
    }
    drop(channels);
    drop(result_tx);
    for receiver in receivers {
        receiver.join().unwrap();
    }

    let mut seen = vec![0; total.div_ceil(64)];
    for _ in 0..workers {
        let words = result_rx.recv().unwrap();
        assert_eq!(seen.len(), words.len());
        for (word, delivered) in seen.iter_mut().zip(words) {
            assert_eq!(*word & delivered, 0);
            *word |= delivered;
        }
    }
    assert!(result_rx.recv().is_err());
    let mut checksum = 0;
    for value in 0..total {
        assert_ne!(seen[value / 64] & (1 << (value % 64)), 0);
        checksum += value as i64;
    }
    checksum
}
