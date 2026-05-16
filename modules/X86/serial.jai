
out :: inline (port: u16, value: u8) {
    #asm {
        mov d: gpr === d, port;
        mov a: gpr === a, value;
        out.b d, a;
    }
}

out :: inline (port: u16, value: u32) {
    #asm {
        mov d: gpr === d, port;
        mov a: gpr === a, value;
        out.d d, a;
    }
}

in :: inline (port: u16, $T: Type) -> T {
    result: T;
    #asm {
        mov d: gpr === d, port;
        in?T a, d;
        mov result, a: gpr === a;
    }
    return result;
}

SERIAL_PORT_COM1 :: 0x3F8;
init_serial :: () -> (success: bool) {
    out(SERIAL_PORT_COM1 + 1, 0x00);    // Disable all interrupts
    out(SERIAL_PORT_COM1 + 3, 0x80);    // Enable DLAB (set baud rate divisor)
    out(SERIAL_PORT_COM1 + 0, 0x03);    // Set divisor to 3 (lo byte) 38400 baud
    out(SERIAL_PORT_COM1 + 1, 0x00);    //                  (hi byte)
    out(SERIAL_PORT_COM1 + 3, 0x03);    // 8 bits, no parity, one stop bit
    out(SERIAL_PORT_COM1 + 2, 0xC7);    // Enable FIFO, clear them, with 14-byte threshold
    out(SERIAL_PORT_COM1 + 4, 0x0B);    // IRQs enabled, RTS/DSR set
    out(SERIAL_PORT_COM1 + 4, 0x1E);    // Set in loopback mode, test the serial chip
    out(SERIAL_PORT_COM1 + 0, 0xAE);    // Test serial chip (send byte 0xAE and check if serial returns same byte)

    // Check if serial is faulty (i.e: not same byte as sent)
    if in(SERIAL_PORT_COM1 + 0, u8) != 0xAE {
        return false;
    }

    // If serial is not faulty set it in normal operation mode
    // (not-loopback with IRQs enabled and OUT#1 and OUT#2 bits enabled)
    out(SERIAL_PORT_COM1 + 4, 0x0F);
    return true;
}

serial_transmit_empty :: inline () -> bool {
    return (in(SERIAL_PORT_COM1 + 5, u8) & 0x20) > 0;
}

serial_send :: (byte: u8) {
    while !serial_transmit_empty() {}

    out(SERIAL_PORT_COM1, byte);
}

serial_send :: (str: string) {
    for str {
        while !serial_transmit_empty() {}
        out(SERIAL_PORT_COM1, it);
    }
}
