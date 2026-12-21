use std::{
    env, fs,
    io::{self, BufWriter, Read, Write},
    path::Path,
    process,
};

fn copy_chunks(
    mut input: fs::File,
    width: usize,
    mut write: impl FnMut(&[u8]) -> io::Result<()>,
) -> io::Result<usize> {
    let mut buffer = vec![0; width];
    let mut total = 0;
    loop {
        let count = input.read(&mut buffer)?;
        if count == 0 {
            return Ok(total);
        }
        write(&buffer[..count])?;
        total += count;
    }
}

fn copy_stream(from: &Path, to: &Path, width: usize, mode: Option<&str>) -> io::Result<usize> {
    let input = fs::File::open(from)?;
    let mut output = fs::File::create(to)?;
    if mode == Some("reopen") {
        drop(output);
        return copy_chunks(input, width, |chunk| {
            fs::OpenOptions::new()
                .append(true)
                .open(to)?
                .write_all(chunk)
        });
    }
    let mut output = match mode {
        Some("buffered") => BufWriter::new(output),
        Some("buffered-32k") => BufWriter::with_capacity(32 * 1024, output),
        Some("buffered-128k") => BufWriter::with_capacity(128 * 1024, output),
        _ => return copy_chunks(input, width, |chunk| output.write_all(chunk)),
    };
    let length = copy_chunks(input, width, |chunk| output.write_all(chunk))?;
    output.flush()?;
    Ok(length)
}

fn main() {
    let args: Vec<_> = env::args_os().collect();
    if (4..=5).contains(&args.len()) {
        let width: usize = args[3].to_str().unwrap().parse().unwrap();
        assert!(width > 0);
        let total = copy_stream(
            Path::new(&args[1]),
            Path::new(&args[2]),
            width,
            args.get(4).and_then(|mode| mode.to_str()),
        )
        .unwrap_or_else(|_| process::exit(2));
        println!("{total}");
        return;
    }
    if args.len() != 3 {
        process::exit(2);
    }
    let data = fs::read(&args[1]).unwrap_or_else(|_| process::exit(2));
    fs::write(&args[2], &data).unwrap_or_else(|_| process::exit(2));
    println!("{}", data.len());
}
