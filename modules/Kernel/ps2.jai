
PS2_DATA    :: 0x60;
PS2_STATUS  :: 0x64;
PS2_COMMAND :: 0x64;

wait_read :: inline () {
    while !(in(PS2_STATUS, u8) & 1) {
        #asm { pause; };
    }
}

wait_write :: inline () {
    while (in(PS2_STATUS, u8) & 2) {
        #asm { pause; };
    }
}

ps2_read :: inline () -> u8 {
    wait_read();
    return in(PS2_DATA, u8);
}

ps2_write :: inline (data: u8) {
    wait_write();
    out(PS2_DATA, data);
}

ps2_write_port1 :: inline (data: u8) {
    wait_write();
    out(PS2_DATA, data);
}

ps2_write_port2 :: inline (data: u8) {
    out(PS2_COMMAND, 0xD4);
    wait_write();
    print("write p2: %\n", data);
    out(PS2_DATA, data);
}

ps2_wait_for_ack :: inline ($do_assert := true) -> success:bool {
    s := ps2_read();
    #if do_assert assert(s == 0xFA);
    return s == 0xFA;
}

init_ps2 :: () {
    // out(PS2_COMMAND, 0xAD); // disable p1
    // out(PS2_COMMAND, 0xA7); // disable p2
    // in(PS2_DATA, u8); // flush output buffer

    // out(PS2_COMMAND, 0x20); // read control config
    // controller_config := ps2_read();
    // controller_config &= ~cast(u8)0b11; // disable interrupts
    // out(PS2_COMMAND, 0x60); // write control config
    // ps2_write(controller_config); // write control config

    // out(PS2_COMMAND, 0xA8); // enable p2
    // out(PS2_COMMAND, 0x20); // read control config
    // controller_config = ps2_read();
    // is_dual_channel := (controller_config & 0b100000) == 0;
    // out(PS2_COMMAND, 0xA7); // disable p2
controller_config : u8 = 0;
is_dual_channel := true;



    {
        out(PS2_COMMAND, 0xAE); // enable p1
        ps2_write_port1(0xFF);
        a := ps2_read();
        b := in(PS2_DATA, u8);
        c := in(PS2_DATA, u8);
        d := in(PS2_DATA, u8);
        print("a: %, %, % %\n", a, b, c, d);

        ps2_write_port1(0xF6);
        ps2_write_port1(0xF4);

    }

    if is_dual_channel {
        // out(PS2_COMMAND, 0xA8); // enable p2
        {
            out(PS2_COMMAND, 0xA8); // enable p1
            ps2_write_port2(0xFF);
            ps2_wait_for_ack();
            // a := ps2_read();
            b := in(PS2_DATA, u8);
            c := in(PS2_DATA, u8);
            d := in(PS2_DATA, u8);
            print("a: %, %, %\n", b, c, d);
        }

        ps2_write_port2(0xF3);
        mouse_state.sequence_cursor = 0;
        mouse_state.sequence = .[0xF3, 100, 0xF4];
        // ps2_wait_for_ack();
        // ps2_write_port2(100);
        // ps2_wait_for_ack();
        // ps2_write_port2(0xF4);
        // ps2_wait_for_ack();
    }

    // out(PS2_COMMAND, 0x20); // read control config
    // controller_config = ps2_read();
    // // controller_config |= 0b11;
    // out(PS2_COMMAND, 0x60); // write control config
    // ps2_write(controller_config); // write control config

    register_irq_handler(1, ps2_isr1);
    register_irq_handler(12, ps2_isr12);
}

ps2_isr1 :: () {
    in(PS2_DATA, u8);
    print("ps2 interrupt 1\n");
}

mouse_state: struct {
    state: enum {
        RESETTING;
        PENDING; // pending response bytes
        READY;   // ready for operation, waits for movement and button events
        X_MOVEMENT;
        Y_MOVEMENT;
    } = .PENDING;
    last_byte: u8;
    last_sign_and_overflow: u16;
    sign_and_overflow: u16;

    sequence_cursor: s64;
    sequence: []u8;
}

PS2_Y_OVERLFOW :: 0x80;
PS2_X_OVERLFOW :: 0x40;
PS2_Y_SIGN     :: 0x20;
PS2_X_SIGN     :: 0x10;

ps2_isr12 :: () {
    using mouse_state;
    status := in(PS2_STATUS, u8);

    b0 := in(PS2_DATA, u8);
    defer last_byte = b0;

    gpu :: #import "Gpu";

    if state == {
    case .RESETTING;
        if b0 == {
        case 0xFA; return;
        case 0xAA; return;
        case 0xFF; print("Failed to reset mouse!!!\n");
        }

        print("mouse id: %\n", b0);
        state = .READY;
        return;
    case .PENDING;
        if b0 == {
        case 0xFA;
            sequence_cursor += 1;
            if sequence_cursor < sequence.count {
                ps2_write_port2(sequence[sequence_cursor]);
            } else {
                // ps2_write_port2(0xF4);
                state = .READY;
            }
        }
        return;
    case .READY;
        if b0 & 0x8 {
            sign_and_overflow = b0;
            mouse_left_down = (b0 & 1) > 0;
        }

        state = .X_MOVEMENT;
    case .X_MOVEMENT;
        dx := cast(s32)b0;
        if (sign_and_overflow & PS2_X_OVERLFOW) {
            if (last_sign_and_overflow & PS2_X_OVERLFOW) && (last_sign_and_overflow & PS2_X_SIGN) != (sign_and_overflow & PS2_X_SIGN) {
                // if the last event was an overflow, and the signs don't match we flip the current sign to be the last one
                sign_and_overflow ^= PS2_X_SIGN;
            }

            if sign_and_overflow & PS2_X_SIGN      dx = 0xFFFFFF00;
            else                                   dx = 0x000000FF;
        } else if sign_and_overflow & PS2_X_SIGN   dx = dx | 0xFFFFFF00;


        screen_size := gpu.dadapter.get_size(gpu.dadapter);
        mouse_x = clamp(mouse_x + dx, 0, screen_size.width);
        state = .Y_MOVEMENT;

    case .Y_MOVEMENT;
        dy := cast(s32)b0;
        if (sign_and_overflow & PS2_Y_OVERLFOW) {
            if (last_sign_and_overflow & PS2_Y_OVERLFOW) && (last_sign_and_overflow & PS2_Y_SIGN) != (sign_and_overflow & PS2_Y_SIGN) {
                // if the last event was an overflow, and the signs don't match we flip the current sign to be the last one
                sign_and_overflow ^= PS2_Y_SIGN;
            }

            if sign_and_overflow & PS2_Y_SIGN      dy = 0xFFFFFF00;
            else                                   dy = 0x000000FF;
        } else if sign_and_overflow & PS2_Y_SIGN   dy = dy | 0xFFFFFF00;

        screen_size := gpu.dadapter.get_size(gpu.dadapter);
        mouse_y = clamp(mouse_y - dy, 0, screen_size.height);
        // gpu.move_cursor(gpu.dadapter, cast(u32)mouse_x, cast(u32)mouse_y);

        state = .READY;
        mouse_dirty = true;
        last_sign_and_overflow = sign_and_overflow;
    }

    // mouse_y = clamp(mouse_y - b2, 0, cast(s32)screen_h);
}
