
gcd :: (a: $T, b: T) -> T {

    while b != 0 {
        r := a % b;
        a = b;
        b = r;
    }

    return a;
}

main :: () {
    context.allocator = .{page_allocator_proc, null};
    // context.print_style.default_format_int.base = 16;
    context.print_style.default_format_struct.use_newlines_if_long_form = true;

    init_serial();
    print("image base: 0x%\n", formatInt(cast(u64)uefi.get_image_base(), base=16));
    data := boot_fs.load_boot_image();
    for_expansion :: boot_fs.for_expansion;


    kernel_img: boot_fs.Input_File;
    for data {
        if it.name == "kernel" kernel_img = it;
    }

    // gop: *uefi.Graphics_Output_Protocol;
    // if uefi.system_table.boot_services.locate_protocol(*uefi.GRAPHICS_OUTPUT_PROTOCOL, null, xx *gop) != .SUCCESS {
    //     log_error("Unable to get graphics output protocol\n");
    //     return;
    // }

    // max_w, max_h: u32 = 0;
    // chosen_modes: [3]s32 = .[-1, -1, -1];
    // mode_infos: [3]uefi.Graphics_Mode_Info;
    // {
    //     i : u32 = 0;
    //     while true {
    //         defer i += 1;
    //         size: u32;
    //         modes: *uefi.Graphics_Mode_Info;
    //         s := gop.query_mode(gop, i, *size, *modes);
    //         if s != .SUCCESS break;

    //         // print("mode %:\n", i);
    //         c: []uefi.Graphics_Mode_Info = .{ size / size_of(uefi.Graphics_Mode_Info), modes };
    //         for c {
    //             // chosen_modes[0] = cast(s32)i;
    //             // mode_infos[0] = it;

    //             div := gcd(it.width, it.height);
    //             ratio_w := it.width / div;
    //             ratio_h := it.height / div;
    //             chosen_modes[2] = cast(s32)i;
    //             mode_infos[2] = it;
    //             if it.width > max_w && it.height > max_h {
    //                 chosen_modes[1] = cast(s32)i;
    //                 mode_infos[1] = it;
    //                 if ratio_w == 4 && ratio_h == 3 {
    //                     chosen_modes[0] = cast(s32)i;
    //                     mode_infos[0] = it;
    //                 }
    //             }
    //             // print("   mode_info: %\n", it);
    //         }
    //             // break;
    //     }
    // }

    // chosen_mode: s32 = -1;
    // mode_info: uefi.Graphics_Mode_Info;
    // for chosen_modes {
    //     if it != -1 {
    //         chosen_mode = it;
    //         mode_info = mode_infos[it_index];
    //         break;
    //     }
    // }

    // if chosen_mode == -1 {
    //     log_error("Unable to find any suitable graphics modes!\n");
    //     return;
    // }

    // print("Graphics mode %: %\n", chosen_mode, mode_info);

    // if gop.set_mode(gop, cast(u32)chosen_mode) != .SUCCESS {
    //     log_error("Unable to set graphics mode!\n");
    //     return;
    // }

    // fb := cast(*u8)gop.mode.frame_buffer_base;
    // print("%\n", gop.mode.*);
    // {
    //     y := 0;
    //     pitch := mode_info.width * 4;
    //     while y < mode_info.height {
    //         defer y += 1;
    //         x := 0;
    //         while x < pitch {
    //             defer x += 4;
    //             fb[y * pitch + x + 0] = 255;
    //             fb[y * pitch + x + 1] = 0;
    //             fb[y * pitch + x + 2] = 0;
    //             fb[y * pitch + x + 3] = 255;
    //         }
    //     }
    // }

    // {
    //     y := 0;
    //     pitch := mode_info.width * 4;
    //     while y < mode_info.height {
    //         defer y += 1;
    //         x := 0;
    //         while x < pitch / 2 {
    //             defer x += 4;
    //             fb[y * pitch + x + 0] = 0;
    //             fb[y * pitch + x + 1] = 0;
    //             fb[y * pitch + x + 2] = 255;
    //             fb[y * pitch + x + 3] = 255;
    //         }
    //     }
    // }

    // init_paging();
    // init_pci();

    xsdp: *Xsdp = uefi.find_xsdp();
    xsdt: *Acpi_Header = xsdp.xsdt_address;
    memory_map := uefi.get_memory_map();

    // while true { #asm { pause; }; }
    // return;
    for memory_map {
        print("%\n", it);
    }

    #import "X86";

    init_paging();
    load_gdt();
    load_idt();

    #if false {
        success, kernel := parse_elf(.{ kernel_img.data.count, kernel_img.data.data });
        if !success {
            log_error("Unable to parse kernel elf file\n");
            exit(0);
        }
        
        smallest_load_address := cast,no_check(u64)-1;
        for kernel.segments {
            if it.type != .LOAD continue;
            data := get_segment_data(kernel, *it);

            // print("% % %\n", formatInt(cast(u64)kernel.content.data, base=16), formatInt(cast(u64)data.data, base=16), it.flags);
            assert(cast(u64)data.data & 0xFFF == 0);

            if it.vaddr < smallest_load_address {
                smallest_load_address = it.vaddr;
            }

            page_count := (it.memsz + 4096 - 1) / 4096;
            assert(address_table_index(it.vaddr, 4) == KERNEL_LEVEL4_PAGE_INDEX);
            if it.memsz == it.filesz {
                map_address_range(it.vaddr, cast(u64)data.data, page_count, writable=(it.flags & .WRITE) > 0, executable=(it.flags & .EXE) > 0);
            } else {
                dest := identity_allocate_pages(page_count, writable=(it.flags & .WRITE) > 0, executable=(it.flags & .EXE) > 0);
                map_address_range(it.vaddr, dest, page_count, writable=(it.flags & .WRITE) > 0, executable=(it.flags & .EXE) > 0);
                memcpy(cast(*void)dest, data.data, cast(s64)it.filesz);
                memset(cast(*void)dest + it.filesz, 0, cast(s64)(it.memsz - it.filesz));
            }
        }
    } else {
        success, kernel := parse_pe(.{ kernel_img.data.count, kernel_img.data.data });
        if !success {
            log_error("Unable to parse kernel elf file\n");
            exit(0);
        }
    
        base : u64 = kernel.optional_header.pe32plus.windows.image_base;
    
        smallest_load_address := cast,no_check(u64)-1;
        for kernel.section_headers {
            data := get_section_data(kernel, it_index);

            // assert(cast(u64)data.data & 0xFFF == 0);

            if base + it.virtual_address < smallest_load_address {
                smallest_load_address = base + it.virtual_address;
            }

            page_count := (it.virtual_size + 4096 - 1) / 4096;
            // assert(address_table_index(it.virtual, 4) == KERNEL_LEVEL4_PAGE_INDEX);
            if it.virtual_size == it.size_of_raw_data && (cast(u64)data.data & 0xFFF) == 0 {
                map_address_range(base + it.virtual_address, cast(u64)data.data, page_count, writable=(it.characteristics & .MEM_WRITE) > 0, executable=(it.characteristics & .MEM_EXECUTE) > 0);
            } else {
                dest := identity_allocate_pages(page_count, writable=true, executable=false);
                map_address_range(base + it.virtual_address, dest, page_count, writable=(it.characteristics & .MEM_WRITE) > 0, executable=(it.characteristics & .MEM_EXECUTE) > 0);
                memcpy(cast(*void)dest, data.data, cast(s64)it.size_of_raw_data);
                if it.virtual_size > it.size_of_raw_data {
                    memset(cast(*void)dest + it.size_of_raw_data, 0, cast(s64)(it.virtual_size - it.size_of_raw_data));
                }
            }
        }
    }

    kernel_stack_base := smallest_load_address & ~0xFFF;
    kernel_stack_page_count := cast(u64)0x20000 / 0x1000; // 128kb / page size

    kernel_stack_end := kernel_stack_base - kernel_stack_page_count * 0x1000;

    addr := kernel_stack_end;
    while addr < kernel_stack_base {
        paddr := allocate_phsyical_pages(1);
        map_address(addr, paddr, writable=true);
        assert(address_table_index(addr, 4) == KERNEL_LEVEL4_PAGE_INDEX);
        addr += 0x1000;
    } 

    // kernel_main := cast(*void)kernel.header.entry;
    kernel_main := cast(*void)(base + kernel.optional_header.pe32plus.base.address_of_entry_point);
    parameters := Kernel_Parameters.{
        stack_base = kernel_stack_base,
        stack_count = kernel_stack_page_count,
        root_page_table = *root_page_table,
        xsdp_physical=xsdp,
        xsdt_physical=xsdt,

        physical_allocator_memory_map_index = physical_allocator_memory_map_index,
        physical_allocator_memory_map_offset = physical_allocator_memory_map_offset,

        memory_map = uefi.memory_map,
        bootimg = data,
    };
    parameters_array := *Kernel_Parameters.[*parameters];

    copy_old_allocations();

    call_kernel_main(kernel_main, parameters_array.data, kernel_stack_base);

    while true {
        #asm { pause; };
    }
}

#import "Basic";
#import "executable_formats";
uefi :: #import "UEFI";
boot_fs :: #import "Boot_Fs";
#import "Kernel";
