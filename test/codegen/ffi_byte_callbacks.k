// Both callback directions must agree on the pointed-to byte qualifier.
extern ptr fn read_byte(fp: u64, data: const u8&) -> u8;
extern ptr fn write_byte(fp: u64, data: u8&, value: u8);

export raw "k_test_read_byte" fn get_byte(data: const u8&) -> u8 { data }

export raw "k_test_write_byte" fn set_byte(data: u8&, value: u8) {
    data = value;
}

fn main() {
    var bytes: u8[2] = [7, 11];
    let get = c_fn_ptr(get_byte);
    let put = c_fn_ptr(set_byte);
    assert(read_byte(get, bytes[1]) == 11);
    write_byte(put, bytes[1], 42);
    assert(bytes[0] == 7 && read_byte(get, bytes[1]) == 42);
    print("byte callbacks ok");
}
