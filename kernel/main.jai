#import "Gpu";

Window :: struct {
    using rect: Rect;
}

window: Window = .{
    x = 300,
    y = 300,
    width = 300,
    height = 300,
};

window_cursor_offset: Point;
window_locked: s64 = -1;

main :: () {
    #import "Boot_Fs";

    context.allocator = .{heap_allocator_proc, null};
    // context.print_style.default_format_int.base = 16;
    context.print_style.default_format_struct.use_newlines_if_long_form = true;
    default_context = context;

    init_serial();
    assert(__command_line_arguments.count == 1);
    kernel_parameters_init := (cast(*Kernel_Parameters)__command_line_arguments[0]).*;
    assert(kernel_parameters_init.magic == KERNEL_PARAMETERS_MAGIC);

    print("hello kernel\n");

    init_paging_kernel(*kernel_parameters_init);
    print("init paging\n");
    load_gdt();
    print("loaded gdt\n");
    load_idt();
    print("loaded idt\n");

    init_heap();

    init_kernel(kernel_parameters_init);

    init_pic();
    init_pit();
    init_syscall();

    init_acpi(kernel_parameters_init.xsdp_physical, kernel_parameters_init.xsdt_physical);
    init_pci();

    cursor: []u8;
    for kernel_parameters.bootimg {
        if it.name == "sus_cursor.bmp" cursor = it.data;
    }

    x_count := 64 * 4 / 8;
    for y: 0..31 {
        start := cast(*u64)*cursor.data[y * 64 * 4];
        end := cast(*u64)*cursor.data[(63 - y) * 64 * 4];
        x := 0;
        while x < x_count {
            defer x += 1;
            tmp := end.*;
            end.* = start.*;
            start.* = tmp;
            start += 1;
            end += 1;
        }
    }

    init_ps2();
    #asm { sti; };

    dadapter.set_cursor(dadapter, cursor);

    a := 0.0;
    #import "Math";
    while true {
        // #asm { cli; };
        // x := cast(u32)(800 + sin(a) * 200.0);
        if mouse_dirty {
            mouse_dirty = false;
            if mouse_left_down {
                mouse := Point.{ mouse_x, mouse_y };
                if window_locked == -1 && rect_contains(*window.rect, mouse) {
                    window_locked = 0;
                    window_cursor_offset = window.position - mouse;
                }
            } else {
                window_locked = -1;
            }
        }

        screen_size := dadapter.get_size(dadapter);
        if window_locked >= 0 {
            mouse := Point.{ mouse_x, mouse_y };
            window.position = clamp(mouse + window_cursor_offset, .{0, 0}, to_point(screen_size) - window.size);
        }

        dadapter.clear(dadapter);
        dadapter.draw_rectangle(dadapter, window.position, window.size, 0xFF0000FF);
        dadapter.swap(dadapter);
        // move_cursor(dadapter, 200, 200);

        // if mouse_dirty {
        //     mouse_dirty = false;
        //     // move_cursor(dadapter, cast(u32)mouse_x, cast(u32)mouse_y);
        // }

        a += 0.01;
        // #asm { sti; };
    }

    load_process_from_bootimg("init.exe");
    load_process_from_bootimg("simple_exe.exe");

    // #asm { sti; };
    // schedule();

    // switch_to_process(proc);
    // jump_to_user_mode(cast(*void)user_function, 0x002);

    while true {
        #asm { pause; };
    }
}


user_function :: () #c_call {
    do_syscall();

    while true {
        #asm { pause; };
    }
}

#import "Basic";
#import "X86";
#import "Kernel";
