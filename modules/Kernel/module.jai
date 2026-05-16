
KERNEL_LEVEL4_PAGE_INDEX :: 255;
// KERNEL_HEAP_VIRTUAL_ADDRESS :: 

KERNEL_PARAMETERS_MAGIC :: 0xcafebabe;
Kernel_Parameters :: struct {
    magic: u32 = KERNEL_PARAMETERS_MAGIC;

    stack_base: u64;
    stack_count: u64;

    root_page_table: *Page_Table;
    xsdp_physical: *Xsdp;
    xsdt_physical: *void;

    physical_allocator_memory_map_index: u64;
    physical_allocator_memory_map_offset: u64;

    memory_map: []Memory_Descriptor;

    bootimg: Boot_Image;
}

kernel_parameters: Kernel_Parameters;
init_kernel :: (kernel_parameters_: Kernel_Parameters) {
    kernel_parameters = kernel_parameters_;
    kernel_parameters.bootimg.data = array_copy(kernel_parameters.bootimg.data); // copy to our heap

    processor_state := New(Processor_State);
    processor_state.tss = *tss;
    write_msr(.IA32_KERNEL_GS_BASE, cast(u64)processor_state);
    write_msr(.IA32_GS_BASE, cast(u64)processor_state);

    register_irq_handler(0, process_switch_isr);
}

heap_level4_entry: u64;
heap_memory_descriptor_index: u64 = cast,no_check(u64)-1;
heap_base_virtual_address: u64;
heap_allocator_offset: u64;

virtual_heap_level4_entry: u64;
virtual_heap_base_virtual_address: u64;
virtual_heap_allocator_offset: u64;

init_heap :: () {
    assert(heap_memory_descriptor_index == cast,no_check(u64)-1);
    memory_map := get_memory_map();

    max_size: u64 = 0;
    for memory_map {
        if !is_usable(*it) continue;

        if it.size > max_size {
            max_size = it.size;
            heap_memory_descriptor_index = cast(u64)it_index;
        } 
    }

    map := memory_map[heap_memory_descriptor_index];

    // @TODO: make sure heap fits within this table.
    heap_level4_entry = KERNEL_LEVEL4_PAGE_INDEX - 1;
    heap_base_virtual_address = table_index_address(heap_level4_entry, 4);
    page_size := Page_Size._1G;
    paddr_masked := map.physical_address & virtual_address_mask(page_size);
    success := map_address_range(heap_base_virtual_address, paddr_masked, (map.size * byte_size(._4K) + byte_size(page_size) - 1 ) / byte_size(page_size), page_size, writable=true);
    if !success log_error("Failed mapping heap\n");
    heap_base_virtual_address += (map.physical_address - paddr_masked);

    heap_allocator_offset = 0;

    print("Heap Base: va = 0x%, pa = 0x%\n", formatInt(heap_base_virtual_address, base=16), formatInt(map.physical_address, base=16));


    virtual_heap_level4_entry = heap_level4_entry - 1;
    virtual_heap_base_virtual_address = table_index_address(virtual_heap_level4_entry, 4);
    virtual_heap_allocator_offset = 0;
}

heap_allocate_pages :: (requested_size: s64, zero := false) -> *void {
    size := cast(u64)align_forward(requested_size, 4096);
    result := heap_base_virtual_address + heap_allocator_offset;
    heap_allocator_offset += size;
    if zero memset(cast(*void)result, 0, cast(s64)size);
    return cast(*void)result;
}

virtual_heap_reallocate_pages :: (virtual_address: *void, physical_address: *void, requested_size: s64, writable := true, executable := false, user_accessable := false) -> *void {
    end := cast(u64)virtual_address + cast(u64)requested_size;
    end = cast(u64)align_forward(cast(s64)end, 4096);
    if end < virtual_heap_base_virtual_address return null; // invalid address
    offset := end - virtual_heap_base_virtual_address;
    if offset != virtual_heap_allocator_offset {
        return virtual_heap_allocate_pages(physical_address, requested_size, writable, executable, user_accessable);
    }


    virtual_heap_allocator_offset = (cast(u64)virtual_address & ~0xFF) - virtual_heap_base_virtual_address;
    return virtual_heap_allocate_pages(physical_address, requested_size, writable, executable, user_accessable);
}

virtual_heap_allocate_pages :: (physical_address: *void, requested_size: s64, writable := true, executable := false, user_accessable := false) -> *void {
    offset := cast(u64)physical_address & 0xFFF;
    start := cast(u64)physical_address & ~0xFFF;
    end := start + offset + cast(u64)requested_size;
    assert(end >= start);
    size := cast(u64)align_forward(cast(s64)(end - start), 4096);
    result := virtual_heap_base_virtual_address + virtual_heap_allocator_offset;

    print("virt heap alloc: % -> %\n", cast(*void)result, cast(*void)(result + size));
    success := map_address_range(result, start, size / 4096, writable=writable, executable=executable, user_accessable=user_accessable);
    if !success {
        return null;
    }

    virtual_heap_allocator_offset += size;

    return cast(*void)(result + offset);
}

heap_allocator_proc :: (mode: Allocator_Mode, requested_size: s64, old_size: s64, old_memory: *void, allocator_data: *void) -> *void {
    if #complete mode == {
        case .FREE;
            return null;
        case .RESIZE; #through;
        case .ALLOCATE;
            result := heap_allocate_pages(requested_size);

            if mode == .RESIZE {
                size_to_copy := min(old_size, requested_size);
                if result && size_to_copy  memcpy(cast(*void)result, old_memory, size_to_copy);
            }
            
            return cast(*void)result;
            
        case .STARTUP;      #through;
        case .SHUTDOWN; 
            return null;

        case .THREAD_START; #through;
        case .THREAD_STOP;
            assert(false, "Multithreaded access is not supported by page_allocator_proc.\n");
            return null;

        case .CREATE_HEAP; #through;
        case .DESTROY_HEAP;
            assert(false, "Create/Destroy heap are not supported by page_allocator_proc (yet?)\n");
            return null;

        case .IS_THIS_YOURS;
            return cast(*void)1;

        case .CAPS;
            if old_memory { <<cast(*string)old_memory = CAPS_VERSION_STRING; }
            return cast(*void)(Allocator_Caps.HINT_I_AM_A_FAST_BUMP_ALLOCATOR);
    }
}

Trap_Frame :: struct {
    pad: u64;
    rsi: u64;
    rdi: u64;
    rax: u64;
    rdx: u64;
    r8: u64;
    r9: u64;
    r10: u64;
    rbp: u64;

    return_rip: u64;
    cs: u64 = GDT_USER_CODE_SELECTOR | 3;
    flags: u64 = 0x202;
    rsp: u64;
    ss: u64 = GDT_USER_DATA_SELECTOR | 3;
}

// Maintained in GS
Processor_State :: struct {
    current_process: *Process;
    tss: *Tss;

    saved_flags: u64;
    saved_rip: u64;
    trap_frame: *Trap_Frame;

    process_head, process_tail: *Process;
}

get_processor_state :: inline () -> *Processor_State {
    ps :=  cast(*Processor_State)read_msr(.IA32_GS_BASE);
    return ps;
    // return cast(*Processor_State)read_gs();
}

save_state :: inline (processor_state: *Processor_State, process: *Process) {
    process.saved_state = processor_state.trap_frame.*;
}

restore_state :: inline (processor_state: *Processor_State, process: *Process) {
    processor_state.trap_frame.* = process.saved_state;
    write_cr3(cast(u64)process.root_page_table_physical);
}

schedule :: () {
    using processor_state := get_processor_state();
    c := process_head.next;
    // while c != process_head {
    //     defer c = c.next;
    //     print("Process: % - %\n", cast(*void)c.saved_state.return_rip, cast(*void)c.saved_state.rsp);
    // }
    // print("Process: % - %\n", cast(*void)c.saved_state.return_rip, cast(*void)c.saved_state.rsp);

    if !current_process {
        current_process = process_head;
        write_cr3(cast(u64)current_process.root_page_table_physical);
        jump_to_user_mode(cast(*void)current_process.entry, 0x202, current_process.stack_base);
    } else {
        current_process = current_process.next;
    }
}

// switch_to_process :: inline (using process: *Process) {
//     processor_state := get_processor_state();
//     processor_state.current_process = process;
//     jump_to_user_mode(cast(*void)entry, 0x002, stack_base);
// }

process_switch_isr :: () {
    using processor_state := get_processor_state();
    // print("processor_state: %\n", processor_state.trap_frame.*);

    if trap_frame.return_rip >= 0x00007fc000000000 {
        return;
        // print("Uh-Oh\n");
    }

    if current_process {
        save_state(processor_state, current_process);
        schedule();
        restore_state(processor_state, current_process);
        // print("ps: %\n", processor_state.trap_frame.*);
    }
}

Module :: struct {
    base: u64;
    entry: u64;
    coff: Coff;
}

Process_Dll :: struct {
    #as using module: Module;
    name: string;
    next: *Process_Dll;
}

Process :: struct {
    #as using module: Module;
    next: *Process;
    root_page_table_virtual : *Page_Table;
    root_page_table_physical: *Page_Table;

    dll_map_base: u64 = 0x000000180000000;
    stack_base: u64;
    stack_size: u64; 
    user_process: bool;

    saved_state: Trap_Frame;

    dlls: *Process_Dll;
}

load_process_from_bootimg :: (file: string) -> *Process {
    exe: []u8;
    for kernel_parameters.bootimg {
        if it.name == file exe = it.data;
    }

    success, coff := parse_pe(.{ exe.count, exe.data });
    proc := create_process(coff);
    return proc;
}

create_process :: (coff: Coff) -> *Process {
    proc := New(Process);
    proc.coff = coff;
    proc.root_page_table_virtual, proc.root_page_table_physical = create_address_space();

    processor_state := get_processor_state();
    if processor_state.process_tail {
        processor_state.process_tail.next = proc;
    } else {
        processor_state.process_tail = proc;
        processor_state.process_head = proc;
    }
    proc.next = processor_state.process_head;

    load_exe(proc);

    proc.saved_state.return_rip = proc.entry;
    proc.saved_state.rsp = proc.stack_base;

    return proc;
}

create_address_space :: () -> va: *Page_Table, pa: *Page_Table {
    table := cast(*Page_Table)heap_allocate_pages(size_of(Page_Table));
    table_paddr := lookup_address(table);
    init_page_table(table);
    table.entries[511] = page_entry(table_paddr, writable=true, executable=true);
    copy_level4_entry(table, KERNEL_LEVEL4_PAGE_INDEX);
    copy_level4_entry(table, heap_level4_entry);
    return table, table_paddr;
}

#import "executable_formats";

load_dll :: (process: *Process, name: string) -> *Process_Dll {
    dll := process.dlls;
    while dll {
        if dll.name == name  return dll;
        dll = dll.next;
    }

    dll_data: []u8;
    for kernel_parameters.bootimg {
        if it.name == name dll_data = it.data;
    }

    if !dll_data.data {
        log_error("Dll '%' not found\n", name);
        return null;
    }

    success, coff := parse_pe(.{ dll_data.count, dll_data.data });
    if !success {
        log_error("Error loading dll: %\n", name);
        return null;
    }

    return load_dll(process, coff);
}

load_dll :: (process: *Process, coff: Coff) -> *Process_Dll {
    dll := New(Process_Dll);
    dll.coff = coff;
    dll.base = process.dll_map_base;
    base := dll.base;

    max_vaddr := 0;
    for coff.section_headers {
        section_data_dest := heap_allocate_pages(it.virtual_size);
        section_data_src := get_section_data(coff, it_index);
        memcpy(section_data_dest, section_data_src.data, it.virtual_size);

        paddr, success := lookup_address(section_data_dest);
        if !success {
            log_error("Failed translating section's virtual address when mapping exe.");
            return null;
        }

        section_name := get_section_name(it);
        writable := (it.characteristics & .MEM_WRITE) > 0;
        if section_name == ".idata" writable = true;

        success_mapping := map_address_range(base + it.virtual_address, cast(u64)paddr, (it.virtual_size + 4096 - 1) / 4096, writable=writable, executable=(it.characteristics & .MEM_EXECUTE) > 0, user_accessable=process.user_process);
        if !success_mapping {
            log_error("Failed mapping section while loading exe.");
            return null;
        }

        if it.virtual_address + it.virtual_size > max_vaddr {
            max_vaddr = it.virtual_address + it.virtual_size;
        }
    }

    if coff.optional_header.data_directories.count >= cast(s64)Coff_Data_Directory_Index.Export_Table {
        dir := coff.optional_header.data_directories[Coff_Data_Directory_Index.Export_Table];
        export_directory_table := cast(*Coff_Export_Directory_Table)(base + dir.virtual_address);
        name := to_string(cast(*u8)(base + export_directory_table.name_rva));
        dll.name = name;
    }

    process.dll_map_base = cast(u64)align_forward(cast(s64)base + max_vaddr, 4096);

    return dll;
}

search_dll_for_exported_symbol :: (using dll: *Process_Dll, symbol: string) -> found: bool, address_rva: u64 {
    if coff.optional_header.data_directories.count >= cast(s64)Coff_Data_Directory_Index.Export_Table {
        dir := coff.optional_header.data_directories[Coff_Data_Directory_Index.Export_Table];
        export_directory_table := cast(*Coff_Export_Directory_Table)(base + dir.virtual_address);

        name_table := cast(*u32)(base + export_directory_table.name_ptr_table);
        export_ordinal_table := cast(*u16)(base + export_directory_table.ordinal_table);
        address_table := cast(*Coff_Export_Address_Entry)(base + export_directory_table.export_address_table);

        name_ptr_idx: u32 = 0;
        while name_ptr_idx < export_directory_table.name_ptr_entries {
            defer name_ptr_idx += 1;

            name := to_string(cast(*u8)(base + name_table[name_ptr_idx]));
            if name == symbol {
                at_index := export_ordinal_table[name_ptr_idx];
                print("found sym % -> ord: %, %\n", name, at_index, formatInt(address_table[at_index].rva, base=16));
                return true, address_table[at_index].rva;
            }
        }
    }

    return false, 0;
}

link_dlls :: (process: *Process, using module: *Module) {
    if coff.optional_header.data_directories.count >= cast(s64)Coff_Data_Directory_Index.Import_Table {
        dir := coff.optional_header.data_directories[Coff_Data_Directory_Index.Import_Table];

        if dir.size == 0 return;

        import_directory_table := cast(*Coff_Import_Directory_Table)(base + dir.virtual_address);
        idt_index := 0;
        while import_directory_table[idt_index].import_lookup_table && import_directory_table[idt_index].import_address_table && import_directory_table[idt_index].name_rva {
            defer idt_index += 1;
            name := to_string(cast(*u8)(base + import_directory_table[idt_index].name_rva));

            dll := load_dll(process, name);
            if !dll {
                log_error("Tried loading a non-existent dll: %\n", name);
                continue;
            }

            // search_dll_for_exported_symbol(dll, name);
            print("import dir table: %, %\n", import_directory_table.*, name);

            idx := 0;
            import_lookup := cast(*Coff_Import_Lookup_Entry)(base + import_directory_table[idt_index].import_lookup_table);
            import_address := cast(*u64)(base + import_directory_table[idt_index].import_address_table);
            while (cast(*u64)import_lookup).* != 0 {
                hint := cast(*u16)(base + import_lookup.name);
                name := to_string(cast(*u8)(base + import_lookup.name + 2));
                
                found_symbol, rva :=  search_dll_for_exported_symbol(dll, name);
                print("   % - % -> 0x%\n", hint.*, name, formatInt(dll.base + rva, base=16));

                import_address[idx] = dll.base + rva;

                idx += 1;
                import_lookup += 1;
            }
        }
        
    }
}

load_exe :: (using process: *Process, user_process_ := true) {
    process.user_process = user_process_;

    base = coff.optional_header.pe32plus.windows.image_base;
    entry = base + coff.optional_header.pe32plus.base.address_of_entry_point;
    stack_size = coff.optional_header.pe32plus.windows.size_of_stack_reserve;

    section_addresses: [..]u64;
    array_resize(*section_addresses, coff.section_headers.count);

    for coff.section_headers {
        section_data_dest := heap_allocate_pages(it.virtual_size);
        section_data_src := get_section_data(coff, it_index);
        memcpy(section_data_dest, section_data_src.data, it.virtual_size);

        paddr, success := lookup_address(section_data_dest);
        if !success {
            log_error("Failed translating section's virtual address when mapping exe.");
            return;
        }

        section_addresses[it_index] = cast(u64)paddr;
    }

    current_pt := get_active_page_table();
    write_cr3(cast(u64)root_page_table_physical);
    defer write_cr3(cast(u64)current_pt);

    max_vaddr := 0;
    for coff.section_headers {
        paddr := section_addresses[it_index];

        section_name := get_section_name(it);
        writable := (it.characteristics & .MEM_WRITE) > 0;
        if section_name == ".idata" writable = true;

        // @Note: we map this as writable since we need to update the import directory, then patch later with correct access attributes.
        success_mapping := map_address_range(base + it.virtual_address, paddr, (it.virtual_size + 4096 - 1) / 4096, writable=true, executable=(it.characteristics & .MEM_EXECUTE) > 0, user_accessable=user_process);
        if !success_mapping {
            log_error("Failed mapping section while loading exe.");
            return;
        }
        if it.virtual_address + it.virtual_size > max_vaddr {
            max_vaddr = it.virtual_address + it.virtual_size;
        }

        print("Section: %\n", get_section_name(it));
        print ("   virtual_size:            %\n", cast(*void)it.virtual_size);
        print ("   virtual_address:         %\n", cast(*void)it.virtual_address);
        print ("   size_of_raw_data:        %\n", cast(*void)it.size_of_raw_data);
        print ("   pointer_to_raw_data:     %\n", cast(*void)it.pointer_to_raw_data);
        print ("   pointer_to_relocations:  %\n", cast(*void)it.pointer_to_relocations);
        print ("   pointer_to_line_numbers: %\n", cast(*void)it.pointer_to_line_numbers);
        print ("   number_of_relocations:   %\n", cast(*void)it.number_of_relocations);
        print ("   number_of_line_numbers:  %\n", cast(*void)it.number_of_line_numbers);
        print ("   characteristics:         %\n", it.characteristics);
    }

    stack_kernel_vbase := heap_allocate_pages(cast(s64)stack_size);
    stack_pbase, success := lookup_address(stack_kernel_vbase);
    if !success {
        log_error("Failed to lookup stack phsycial address\n");
        return;
    }

    stack_base = base;
    stack_page_count := stack_size / 0x1000; // 128kb / page size
    stack_end := stack_base - stack_page_count * 0x1000;
    stack_pend := cast(u64)stack_pbase - stack_page_count * 0x1000;

    addr := stack_end;
    paddr := stack_pend;
    while addr < stack_base {
        map_address(addr, paddr, writable=true, user_accessable=user_process);
        addr += 0x1000;
        paddr += 0x1000;
    }

    link_dlls(process, process);

    for coff.section_headers {
        paddr := section_addresses[it_index];
        writable := (it.characteristics & .MEM_WRITE) > 0;

        // @Note: we map this as writable since we need to update the import directory, then patch later with correct access attributes.
        success_mapping := map_address_range(base + it.virtual_address, paddr, (it.virtual_size + 4096 - 1) / 4096, writable=writable, executable=(it.characteristics & .MEM_EXECUTE) > 0, user_accessable=user_process);
        if !success_mapping {
            log_error("Failed mapping section while loading exe.");
            return;
        }
    }
}

#run {
    sb: String_Builder;
    init_string_builder(*sb);
}

dll_thunk :: () #c_call {
    push_context {
        print("hello dll thunk");
    }
}

init_syscall :: () {
    write_msr(.IA32_LSTAR, cast(u64)cast(*void)syscall_stub);

    efer := read_msr(.IA32_EFER);
    write_msr(.IA32_EFER, efer | 1);

    write_msr(.IA32_STAR, ((GDT_USER_DATA_SELECTOR - 8) << 48) | (GDT_CODE_SELECTOR << 32));
    star := read_msr(.IA32_STAR);

    write_msr(.IA32_FMASK, 0x200); // clear interrupts

    #if ACTUAL_OS == .KERNEL {
        Service_Table.init_service_table();
    }
}

#program_export
root_syscall_handler :: (frame: *Common_Cpu_Frame) #c_call {
    push_context {
        print("did syscall: %\n", frame.rax);
    }
}


NtAcceptConnectPort :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtAccessCheck :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void) {

}
NtAccessCheckAndAuditAlarm :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void) {

}
NtAccessCheckByType :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void) {

}
NtAccessCheckByTypeAndAuditAlarm :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void,arg11: *void,arg12: *void,arg13: *void,arg14: *void,arg15: *void) {

}
NtAccessCheckByTypeResultList :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void) {

}
NtAccessCheckByTypeResultListAndAuditAlarm :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void,arg11: *void,arg12: *void,arg13: *void,arg14: *void,arg15: *void) {

}
NtAccessCheckByTypeResultListAndAuditAlarmByHandle :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void,arg11: *void,arg12: *void,arg13: *void,arg14: *void,arg15: *void,arg16: *void) {

}
NtAddAtom :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtAddBootEntry :: (arg0: *void,arg1: *void) {

}
NtAdjustGroupsToken :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtAdjustPrivilegesToken :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtAlertResumeThread :: (arg0: *void,arg1: *void) {

}
NtAlertThread :: (arg0: *void) {

}
NtAllocateLocallyUniqueId :: (arg0: *void) {

}
NtAllocateUserPhysicalPages :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtAllocateUuids :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtAllocateVirtualMemory :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtAreMappedFilesTheSame :: (arg0: *void,arg1: *void) {

}
NtAssignProcessToJobObject :: (arg0: *void,arg1: *void) {

}
NtCallbackReturn :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtCancelDeviceWakeupRequest :: (arg0: *void) {

}
NtCancelIoFile :: (arg0: *void,arg1: *void) {

}
NtCancelTimer :: (arg0: *void,arg1: *void) {

}
NtClearEvent :: (arg0: *void) {

}
NtClose :: (arg0: *void) {

}
NtCloseObjectAuditAlarm :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtCompactKeys :: (arg0: *void,arg1: *void) {

}
NtCompareTokens :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtCompleteConnectPort :: (arg0: *void) {

}
NtCompressKey :: (arg0: *void) {

}
NtConnectPort :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void) {

}
NtContinue :: (arg0: *void,arg1: *void) {

}
NtCreateDebugObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtCreateDirectoryObject :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtCreateEvent :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtCreateEventPair :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtCreateFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void) {

}
NtCreateIoCompletion :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtCreateJobObject :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtCreateJobSet :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtCreateKey :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void) {

}
NtCreateMailslotFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void) {

}
NtCreateMutant :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtCreateNamedPipeFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void,arg11: *void,arg12: *void,arg13: *void) {

}
NtCreatePagingFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtCreatePort :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtCreateProcess :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void) {

}
NtCreateProcessEx :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void) {

}
NtCreateProfile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void) {

}
NtCreateSection :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void) {

}
NtCreateSemaphore :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtCreateSymbolicLinkObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtCreateThread :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void) {

}
NtCreateTimer :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtCreateToken :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void,arg11: *void,arg12: *void) {

}
NtCreateWaitablePort :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtDebugActiveProcess :: (arg0: *void,arg1: *void) {

}
NtDebugContinue :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtDelayExecution :: (arg0: *void,arg1: *void) {

}
NtDeleteAtom :: (arg0: *void) {

}
NtDeleteBootEntry :: (arg0: *void) {

}
NtDeleteFile :: (arg0: *void) {

}
NtDeleteKey :: (arg0: *void) {

}
NtDeleteObjectAuditAlarm :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtDeleteValueKey :: (arg0: *void,arg1: *void) {

}
NtDeviceIoControlFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void) {

}
NtDisplayString :: (arg0: *void) {

}
NtDuplicateObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void) {

}
NtDuplicateToken :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtEnumerateBootEntries :: (arg0: *void,arg1: *void) {

}
NtEnumerateKey :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtEnumerateSystemEnvironmentValuesEx :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtEnumerateValueKey :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtExitProcess :: (arg0: *void) {
    ps := get_processor_state();
    print("exit process: %, %\n", arg0, formatInt(cast(u64)ps, base=16));
}
NtExtendSection :: (arg0: *void,arg1: *void) {

}
NtFilterToken :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtFindAtom :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtFlushBuffersFile :: (arg0: *void,arg1: *void) {

}
NtFlushInstructionCache :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtFlushKey :: (arg0: *void) {

}
NtFlushVirtualMemory :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtFlushWriteBuffer :: () {

}
NtFreeUserPhysicalPages :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtFreeVirtualMemory :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtFsControlFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void) {

}
NtGetContextThread :: (arg0: *void,arg1: *void) {

}
NtGetDevicePowerState :: (arg0: *void,arg1: *void) {

}
NtGetPlugPlayEvent :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtGetWriteWatch :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void) {

}
NtImpersonateAnonymousToken :: (arg0: *void) {

}
NtImpersonateClientOfPort :: (arg0: *void,arg1: *void) {

}
NtImpersonateThread :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtInitializeRegistry :: (arg0: *void) {

}
NtInitiatePowerAction :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtIsProcessInJob :: (arg0: *void,arg1: *void) {

}
NtIsSystemResumeAutomatic :: () {

}
NtListenPort :: (arg0: *void,arg1: *void) {

}
NtLoadDriver :: (arg0: *void) {

}
NtLoadKey :: (arg0: *void,arg1: *void) {

}
NtLoadKey2 :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtLockFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void) {

}
NtLockProductActivationKeys :: (arg0: *void,arg1: *void) {

}
NtLockRegistryKey :: (arg0: *void) {

}
NtLockVirtualMemory :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtMakePermanentObject :: (arg0: *void) {

}
NtMakeTemporaryObject :: (arg0: *void) {

}
NtMapUserPhysicalPages :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtMapUserPhysicalPagesScatter :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtMapViewOfSection :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void) {

}
NtModifyBootEntry :: (arg0: *void) {

}
NtNotifyChangeDirectoryFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void) {

}
NtNotifyChangeKey :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void) {

}
NtNotifyChangeMultipleKeys :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void,arg11: *void) {

}
NtOpenDirectoryObject :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenEvent :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenEventPair :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtOpenIoCompletion :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenJobObject :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenKey :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenMutant :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenObjectAuditAlarm :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void,arg11: *void) {

}
NtOpenProcess :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtOpenProcessToken :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenProcessTokenEx :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtOpenSection :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenSemaphore :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenSymbolicLinkObject :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtOpenThread :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtOpenThreadToken :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtOpenThreadTokenEx :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtOpenTimer :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtPlugPlayControl :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtPowerInformation :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtPrivilegeCheck :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtPrivilegeObjectAuditAlarm :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtPrivilegedServiceAuditAlarm :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtProtectVirtualMemory :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtPulseEvent :: (arg0: *void,arg1: *void) {

}
NtQueryAttributesFile :: (arg0: *void,arg1: *void) {

}
NtQueryBootEntryOrder :: (arg0: *void,arg1: *void) {

}
NtQueryBootOptions :: (arg0: *void,arg1: *void) {

}
NtQueryDebugFilterState :: (arg0: *void,arg1: *void) {

}
NtQueryDefaultLocale :: (arg0: *void,arg1: *void) {

}
NtQueryDefaultUILanguage :: (arg0: *void) {

}
NtQueryDirectoryFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void,arg9: *void,arg10: *void) {

}
NtQueryDirectoryObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void) {

}
NtQueryEaFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void) {

}
NtQueryEvent :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryFullAttributesFile :: (arg0: *void,arg1: *void) {

}
NtQueryInformationAtom :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryInformationFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryInformationJobObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryInformationPort :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryInformationProcess :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryInformationThread :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryInformationToken :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryInstallUILanguage :: (arg0: *void) {

}
NtQueryIntervalProfile :: (arg0: *void,arg1: *void) {

}
NtQueryIoCompletion :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryKey :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryMultipleValueKey :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtQueryMutant :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryOpenSubKeys :: (arg0: *void,arg1: *void) {

}
NtQueryPerformanceCounter :: (arg0: *void,arg1: *void) {

}
NtQueryQuotaInformationFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void) {

}
NtQuerySection :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQuerySecurityObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQuerySemaphore :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQuerySymbolicLinkObject :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtQuerySystemEnvironmentValue :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtQuerySystemEnvironmentValueEx :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQuerySystemInformation :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtQuerySystemTime :: (arg0: *void) {

}
NtQueryTimer :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueryTimerResolution :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtQueryValueKey :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtQueryVirtualMemory :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtQueryVolumeInformationFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtQueueApcThread :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtRaiseException :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtRaiseHardError :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtReadFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void) {

}
NtReadFileScatter :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void) {

}
NtReadRequestData :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtReadVirtualMemory :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtRegisterThreadTerminatePort :: (arg0: *void) {

}
NtReleaseMutant :: (arg0: *void,arg1: *void) {

}
NtReleaseSemaphore :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtRemoveIoCompletion :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtRemoveProcessDebug :: (arg0: *void,arg1: *void) {

}
NtRenameKey :: (arg0: *void,arg1: *void) {

}
NtReplaceKey :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtReplyPort :: (arg0: *void,arg1: *void) {

}
NtReplyWaitReceivePort :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtReplyWaitReceivePortEx :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtReplyWaitReplyPort :: (arg0: *void,arg1: *void) {

}
NtRequestDeviceWakeup :: (arg0: *void) {

}
NtRequestPort :: (arg0: *void,arg1: *void) {

}
NtRequestWaitReplyPort :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtRequestWakeupLatency :: (arg0: *void) {

}
NtResetEvent :: (arg0: *void,arg1: *void) {

}
NtResetWriteWatch :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtRestoreKey :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtResumeProcess :: (arg0: *void) {

}
NtResumeThread :: (arg0: *void,arg1: *void) {

}
NtSaveKey :: (arg0: *void,arg1: *void) {

}
NtSaveKeyEx :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtSaveMergedKeys :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtSecureConnectPort :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void) {

}
NtSetBootEntryOrder :: (arg0: *void,arg1: *void) {

}
NtSetBootOptions :: (arg0: *void,arg1: *void) {

}
NtSetContextThread :: (arg0: *void,arg1: *void) {

}
NtSetDebugFilterState :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtSetDefaultHardErrorPort :: (arg0: *void) {

}
NtSetDefaultLocale :: (arg0: *void,arg1: *void) {

}
NtSetDefaultUILanguage :: (arg0: *void) {

}
NtSetEaFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtSetEvent :: (arg0: *void,arg1: *void) {

}
NtSetEventBoostPriority :: (arg0: *void) {

}
NtSetHighEventPair :: (arg0: *void) {

}
NtSetHighWaitLowEventPair :: (arg0: *void) {

}
NtSetInformationDebugObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtSetInformationFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtSetInformationJobObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtSetInformationKey :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtSetInformationObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtSetInformationProcess :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtSetInformationThread :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtSetInformationToken :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtSetIntervalProfile :: (arg0: *void,arg1: *void) {

}
NtSetIoCompletion :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtSetLdtEntries :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtSetLowEventPair :: (arg0: *void) {

}
NtSetLowWaitHighEventPair :: (arg0: *void) {

}
NtSetQuotaInformationFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtSetSecurityObject :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtSetSystemEnvironmentValue :: (arg0: *void,arg1: *void) {

}
NtSetSystemEnvironmentValueEx :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtSetSystemInformation :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtSetSystemPowerState :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtSetSystemTime :: (arg0: *void,arg1: *void) {

}
NtSetThreadExecutionState :: (arg0: *void,arg1: *void) {

}
NtSetTimer :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void) {

}
NtSetTimerResolution :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtSetUuidSeed :: (arg0: *void) {

}
NtSetValueKey :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtSetVolumeInformationFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtShutdownSystem :: (arg0: *void) {

}
NtSignalAndWaitForSingleObject :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtStartProfile :: (arg0: *void) {

}
NtStopProfile :: (arg0: *void) {

}
NtSuspendProcess :: (arg0: *void) {

}
NtSuspendThread :: (arg0: *void,arg1: *void) {

}
NtSystemDebugControl :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtTerminateJobObject :: (arg0: *void,arg1: *void) {

}
NtTerminateProcess :: (arg0: *void,arg1: *void) {

}
NtTerminateThread :: (arg0: *void,arg1: *void) {

}
NtTestAlert :: () {

}
NtTraceEvent :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtTranslateFilePath :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtUnloadDriver :: (arg0: *void) {

}
NtUnloadKey :: (arg0: *void) {

}
NtUnloadKeyEx :: (arg0: *void,arg1: *void) {

}
NtUnlockFile :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtUnlockVirtualMemory :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtUnmapViewOfSection :: (arg0: *void,arg1: *void) {

}
NtVdmControl :: (arg0: *void,arg1: *void) {

}
NtWaitForDebugEvent :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtWaitForMultipleObjects :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtWaitForSingleObject :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtWaitHighEventPair :: (arg0: *void) {

}
NtWaitLowEventPair :: (arg0: *void) {

}
NtWriteFile :: (handle: *void, event: *void, apc_routine: *void, apc_context: *void, io_status_block: *void, buffer: *void, length: u32, byte_offset: *void, key: *void) {
    s := string.{ cast(s64)length, buffer };
    write_string(s);
}
NtWriteFileGather :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void,arg6: *void,arg7: *void,arg8: *void) {

}
NtWriteRequestData :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void,arg5: *void) {

}
NtWriteVirtualMemory :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void,arg4: *void) {

}
NtYieldExecution :: () {

}
NtCreateKeyedEvent :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtOpenKeyedEvent :: (arg0: *void,arg1: *void,arg2: *void) {

}
NtReleaseKeyedEvent :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtWaitForKeyedEvent :: (arg0: *void,arg1: *void,arg2: *void,arg3: *void) {

}
NtQueryPortInformationProcess :: () {

}


#if ACTUAL_OS == .KERNEL {
    Service_Table :: #import "Service_Table";
}

#load "acpi.jai";
#load "pci.jai";
#load "input.jai";
#load "ps2.jai";

#scope_file
#import "Basic";
#import "UEFI";
#import "X86";
#import "Boot_Fs";

