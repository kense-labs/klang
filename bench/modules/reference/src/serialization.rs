fn encode_uleb(out: &mut Vec<u8>, mut value: u64) {
    while value >= 128 {
        out.push(value as u8 | 128);
        value >>= 7;
    }
    out.push(value as u8);
}

fn read_uleb(bytes: &mut &[u8]) -> Option<u64> {
    let (&first, rest) = bytes.split_first()?;
    if first < 128 {
        *bytes = rest;
        return Some(u64::from(first));
    }
    let mut value = u64::from(first & 127);
    for (i, &byte) in rest.iter().take(9).enumerate() {
        if i == 8 && byte != 1 {
            return None;
        }
        value |= u64::from(byte & 127) << (7 * (i + 1));
        if byte < 128 {
            if byte == 0 {
                return None;
            }
            *bytes = &rest[i + 1..];
            return Some(value);
        }
    }
    None
}

fn payload(frame: &[u8]) -> Option<&[u8]> {
    let mut bytes = frame;
    let payload_size = read_uleb(&mut bytes)?;
    (payload_size == bytes.len() as u64).then_some(bytes)
}

fn values(varint: bool, mut bytes: &[u8], width: usize, mut read: impl FnMut(i64)) -> Option<()> {
    if varint {
        for _ in 0..width {
            let encoded = read_uleb(&mut bytes)?;
            read(((encoded >> 1) as i64) ^ -((encoded & 1) as i64));
        }
        bytes.is_empty().then_some(())
    } else {
        if bytes.len() != width.checked_mul(8)? {
            return None;
        }
        for chunk in bytes.chunks_exact(8) {
            read(i64::from_le_bytes(chunk.try_into().unwrap()));
        }
        Some(())
    }
}

pub fn decode_frames(
    varint: bool,
    rounds: usize,
    width: usize,
    multiplier: i64,
    strategy: &str,
) -> i64 {
    let mut input = Vec::new();
    for i in 1..=width {
        let value = i as i64 * multiplier;
        if varint {
            encode_uleb(&mut input, ((value as u64) << 1) ^ ((value >> 63) as u64));
        } else {
            input.extend_from_slice(&(i as i64).to_le_bytes());
        }
    }
    let mut frame = Vec::new();
    encode_uleb(&mut frame, input.len() as u64);
    frame.extend_from_slice(&input);

    let mut total = 0;
    match strategy {
        "fused" => {
            for _ in 0..rounds {
                values(varint, payload(&frame).unwrap(), width, |value| {
                    total += value
                })
                .unwrap();
            }
        }
        "reuse" => {
            let mut decoded = Vec::with_capacity(width);
            for _ in 0..rounds {
                decoded.clear();
                values(varint, payload(&frame).unwrap(), width, |value| {
                    decoded.push(value)
                })
                .unwrap();
                total += decoded.iter().sum::<i64>();
            }
        }
        "owned" => {
            for _ in 0..rounds {
                let mut decoded = Vec::with_capacity(width);
                values(varint, payload(&frame).unwrap(), width, |value| {
                    decoded.push(value)
                })
                .unwrap();
                total += decoded.iter().sum::<i64>();
            }
        }
        _ => panic!("invalid strategy"),
    }
    total
}
