DEBUG :: true;

#program_export
rsp_base: u64;

Page_Table_Entry :: #type,distinct u64;

Page_Size :: enum u32 {
    _4K :: 1;
    _2M :: 2;
    _1G :: 3;
}

virtual_address_mask :: inline (page_size: Page_Size) -> u64 {
    return ((cast(u64)0x0000FFFFFFFFF000) << ((cast(u64)page_size - 1) * 9));
}

byte_size :: inline (page_size: Page_Size) -> u64 {
    return (u64.[0x1000, 0x1000, 0x200000, 0x40000000])[cast(u32)page_size];
}

page_entry :: inline (address: *void, user_accessable := DEBUG, writable := false, executable := false, cached := true, huge := false) -> Page_Table_Entry {
    return page_entry(cast(u64)address, user_accessable, writable, executable, cached, huge);
}
page_entry :: (address: u64, user_accessable := DEBUG, writable := false, executable := false, cached := true, huge := false) -> Page_Table_Entry {
    result := (address & 0x0000FFFFFFFFF000) | 1;
    if user_accessable result |= (1 << 2);
    if writable result |= 2;
    // if !executable result |= 0x8000000000000000;
    if !cached result |= (1 << 4);
    if huge result |= (1 << 7);
    return cast(Page_Table_Entry)result;
}

attributes :: inline (entry: Page_Table_Entry) -> u64 {
    // return (cast(u64)entry & ~0x0000FFFFFFFFF000);
    return (cast(u64)entry & ~0x0000FFFFFFFFF060); // mask off dirty and accessed
}

is_huge :: inline (entry: Page_Table_Entry) -> bool {
    return (entry & 0x80) > 0;
}

address :: inline (entry: Page_Table_Entry) -> u64 {
    return (cast(u64)entry & 0x0000FFFFFFFFF000);
}

is_present :: inline (entry: Page_Table_Entry) -> bool {
    return (entry & 1) > 0;
}

Page_Table :: struct {
    entries: [512]Page_Table_Entry #align 4096;
}

#program_export
root_page_table: Page_Table;

get_active_page_table :: inline () -> *Page_Table {
    #import "X86";
    cr3 := read_cr3();
    return cast(*Page_Table)cr3;
}

kernel :: #import "Kernel";
init_paging_kernel :: (parameters: *kernel.Kernel_Parameters) {
    uefi :: #import "UEFI";
    #import "Memory";
    copy(uefi.memory_map_descriptors.data, parameters.memory_map.data, parameters.memory_map.count * size_of(uefi.Memory_Descriptor));
    uefi.memory_map = array_view(uefi.memory_map_descriptors, 0, parameters.memory_map.count);

    physical_allocator_memory_map_index = parameters.physical_allocator_memory_map_index;
    physical_allocator_memory_map_offset = parameters.physical_allocator_memory_map_offset;

    root_page_table = parameters.root_page_table.*;

    paddr, found := lookup_address(*root_page_table, cast(u64)*root_page_table);
    if !found {
        log_error("Unable to map page table");
        return;
    }

    root_page_table.entries[511] = page_entry(paddr, writable=true, executable=true);

    #asm { cli; };
    write_cr3(paddr);
}

init_paging :: () {
    root_page_table.entries[511] = page_entry(*root_page_table, writable=true, executable=true);

    uefi :: #import "UEFI";
    memory_map := uefi.get_memory_map();
    for memory_map {

        if it.memory_type == {
            case .LoaderCode; #through;
            case .LoaderData;
                physical_address: u64 = it.physical_address;
                virtual_address: u64 = physical_address;
                if it.virtual_address != 0 virtual_address = it.virtual_address;

                // print("% % %\n", it.memory_type, formatInt(it.physical_address, base=16), it.size);
                // print("     %\n", formatInt(it.physical_address, base=8));
                // print("   % - % - % - %\n",
                //     address_table_index(virtual_address, 4),
                //     address_table_index(virtual_address, 3),
                //     address_table_index(virtual_address, 2),
                //     address_table_index(virtual_address, 1),
                // );

                exe := it.memory_type == .LoaderCode;
                for 0..it.size - 1 {
                    map_address_assume_identity(*root_page_table, virtual_address, physical_address, executable = exe, writable=true);
                    virtual_address += 4096;
                    physical_address += 4096;
                }
            case;
        }
    }


    rsp := read_rsp();

    rsp_page := rsp & ~0xFFF;
    rsp_base_page := rsp_base & ~0xFFF;
    start_rsp := min(rsp_page, rsp_base_page - 0x20000);

    assert(rsp_page <= rsp_base_page);
    map_address_range_assume_identity(*root_page_table, start_rsp, start_rsp, (rsp_base_page - start_rsp) / 0x1000 + 1, writable=true, executable=true);
    // dump_page_table(*root_page_table);
    
    #asm { cli; };
    write_cr3(cast(u64)*root_page_table);
    copy_old_allocations();
}

copy_level4_entry :: (src: *Page_Table, entry_index: u64) {
    dst_table := get_page_table(4);
    src.entries[entry_index] = dst_table.entries[entry_index];
}

get_page_table :: inline (level: u64) -> (virtual_address: *Page_Table) {
    assert(level <= 4);
    table := (0x00007FFFFFFFFFFF << (12 + (4 - level) * 9));
    if table & 0x0000400000000000 {
        table |= 0xFFFF000000000000; // @Robustness: this is to sign extend the address, didn't really think about this too much so it might be wrong
    }
    return cast(*Page_Table)table;
}

allocate_page_table :: () -> *Page_Table {
    addr := cast(*Page_Table)allocate_phsyical_pages(1);
    return addr;
}

// we can't init page table in allocate_page_table, because it's possible it's not mapped there
init_page_table :: inline (table: *Page_Table) {
    #if initializer_of(Page_Table) initializer_of(Page_Table)(table);
    else memset(table, 0, size_of(Page_Table));
}

address_table_index :: inline (virtual_address: u64, level: u64) -> u64 {
    if level == 0 return virtual_address & 0xFFF;
    else return (virtual_address >> (12 + (level - 1) * 9)) & 0x1FF;
}

table_index_address :: inline (index: u64, level: u64) -> u64 {
    if level == 0 return index & 0xFFF;
    else return index << (12 + (level - 1) * 9);
}

lookup_address :: (root_page_table: *Page_Table, virtual_address: u64) -> (physical_address: u64, size: Page_Size) {
    table := root_page_table;
    for #v2 < 1..4 {
        table_index := address_table_index(virtual_address, cast,no_check(u64)it);

        if is_present(table.entries[table_index]) {
            if it == 1 || is_huge(table.entries[table_index]) {
                mask := (u64.[0xFFF, 0xFFF, 0x1FFFFF, 0x3FFFFFFF])[it - 1];
                return address(table.entries[table_index]) + virtual_address & mask, cast(Page_Size)it;
            } else {
                table = cast(*Page_Table)address(table.entries[table_index]);
            }
        } else {
            return 0, ._4K;
        }
    }
    return 0, ._4K;
}

lookup_address :: inline (virtual_address: *$T) -> (physical_address: *T, size: Page_Size) {
    p, s := lookup_address(cast(u64)virtual_address);
    return cast(*T)p, s;
}
lookup_address :: (virtual_address: u64) -> (physical_address: u64, size: Page_Size) {
    indices: u64 = 0;
    for #v2 < 1..4 {
        table := get_page_table(cast,no_check(u64)it) | indices;
        table_index := address_table_index(virtual_address, cast,no_check(u64)it);
        indices <<= 9;
        indices |= (table_index << 12);

        if is_present(table.entries[table_index]) {
            if it == 1 || is_huge(table.entries[table_index]) {
                mask := (u64.[0xFFF, 0xFFF, 0x1FFFFF, 0x3FFFFFFF])[it];
                return address(table.entries[table_index]) + virtual_address & mask, cast(Page_Size)it;
            } else {
                table = cast(*Page_Table)address(table.entries[table_index]);
            }
        } else {
            return 0, ._4K;
        }
    }
    return 0, ._4K;
}

// @Speed: we could sorta merge this function with map_address somehow,
//         since for large ranges we currently have to traverse the page tables
//         for every page we map. instead we could just map while iterating each page.
map_address_range :: (virtual_address: u64, physical_address: u64, count: u64, size: Page_Size = ._4K, writable := false, executable := false, user_accessable := DEBUG, flush := true) -> (success: bool) {
    va := virtual_address;
    pa := physical_address;

    increment: u64 = 0x1000;
    if size == {
        case ._4K;
        case ._2M;
            increment = 0x200000;
        case ._1G;
            increment = 0x40000000;
    }

    va_end := virtual_address + count * increment;

    while va < va_end {
        if !map_address(va, pa, size, writable, executable, user_accessable, flush) {
            return false;
        }

        va += increment;
        pa += increment;
    }

    return true;
}

map_address :: (virtual_address: u64, physical_address: u64, size: Page_Size = ._4K, writable := false, executable := false, user_accessable := DEBUG, flush := true) -> (success: bool) {
    indices: u64 = 0;
    for #v2 < 1..4 {
        table := get_page_table(cast,no_check(u64)it) | indices;
        table_index := address_table_index(virtual_address, cast,no_check(u64)it);
        indices <<= 9;
        indices |= (table_index << 12);

        if it == 1 {
            table.entries[table_index] = page_entry(physical_address, user_accessable=user_accessable, writable=writable, executable=executable);
            if flush flush_page(virtual_address);
        } else {
            if !is_present(table.entries[table_index]) {
                if it == cast(s64)size { // we are a huge page table
                    table.entries[table_index] = page_entry(physical_address, user_accessable=user_accessable, writable=writable, huge=true, executable=executable);
                    if flush flush_page(virtual_address);
                    return true;
                } else {
                    next_level := allocate_page_table();
                    table.entries[table_index] = page_entry(next_level, user_accessable=user_accessable, writable=true, huge=false, executable=true);

                    next_table := get_page_table(cast,no_check(u64)it - 1) | indices;
                    init_page_table(cast(*Page_Table)next_table);
                }
            } else {
                if it == cast(s64)size { // we are a huge page table
                    if !is_huge(table.entries[table_index]) return false;
                    return true;
                }
            }
        }
    }
    return true;
}

map_address_range_assume_identity :: (root_page_table: *Page_Table, virtual_address: u64, physical_address: u64, count: u64, size: Page_Size = ._4K, writable := false, executable := false) -> (success: bool) {
    va := virtual_address;
    pa := physical_address;

    increment: u64 = 4096;
    if size == {
        case ._4K;
        case ._2M;
            increment = 0x200000;
        case ._1G;
            increment = 0x40000000;
    }

    va_end := virtual_address + count * increment;

    while va < va_end {
        if !map_address_assume_identity(root_page_table, va, pa, size, writable, executable) {
            return false;
        }

        va += increment;
        pa += increment;
    }

    return true;
}

map_address_assume_identity :: (root_page_table: *Page_Table, virtual_address: u64, physical_address: u64, size: Page_Size = ._4K, writable := false, executable := false) -> (success: bool) {
    table := root_page_table;
    for #v2 < 1..4 {
        table_index := address_table_index(virtual_address, cast,no_check(u64)it);

        if it == 1 {
            table.entries[table_index] = page_entry(physical_address, writable=writable, executable=executable);
        } else {
            if !is_present(table.entries[table_index]) {
                if it == cast(s64)size { // we are a huge page table
                    table.entries[table_index] = page_entry(physical_address, writable=writable, huge=true, executable=executable);
                    return true;
                } else {
                    next_level := allocate_page_table();
                    table.entries[table_index] = page_entry(next_level, writable=true, huge=false, executable=true);
                    init_page_table(cast(*Page_Table)next_level);
                }

            } else {
                if it == cast(s64)size { // we are a huge page table
                    if !is_huge(table.entries[table_index]) return false;
                    return true;
                }
            }
            table = cast(*Page_Table)address(table.entries[table_index]);
        }
    }
    return true;
}

for_expansion :: (table: *Page_Table, body: Code, flags: For_Flags) #expand {
    for table.entries {
        i := it_index;
        itt := it;
        if is_present(it) {
            `it_index := i;
            `it := itt;
            #insert body;
        }
    }
}

dump_page_table :: (root_page_table: *Page_Table, level: u64 = 4, last_address: u64 = 0, table_is_huge: bool = false) {
    indent :: (n := 0) #expand {
        i: u64 = 0;
        while i < 4 - `level + n {
            print("   ");
            i += 1;
        }
    }

    indent();
    print("Level %\n", level);

    pt_paddr, found := lookup_address(root_page_table, cast(u64)root_page_table);
    if !found {
        log_error("Unable to map page table");
        return;
    }

    {
        contig_start: u64 = 0;
        contig_start_idx: s64 = 0;
        last_end: u64 = 0;
        last_idx: s64 = 0;
        number_contiguous: u64 = 0;
        last_attrib: u64 = 0;

        for root_page_table {
            if address(it) == cast(u64)root_page_table {
                continue;
            }

            if level == 1 || is_huge(it) {
                page_size : u64 = cast(u64)ifx level == 1 then 4096 else ifx level == 2 then 0x200000 else ifx level == 3 then 0x40000000 else 4096;

                if address(it) == last_end + page_size && last_attrib == attributes(it) {
                } else {
                    if number_contiguous > 0 {
                        indent(1);
                        print("idx %-% : % : VaAddr Range 0x% - 0x% : PhAddr Range 0x% - 0x%\n",
                            formatInt(contig_start_idx, minimum_digits=3), formatInt(last_idx, minimum_digits=3),
                            formatInt(last_attrib, base=16),
                            formatInt(last_address | table_index_address(cast(u64)contig_start_idx, level), base=16), formatInt(last_address | table_index_address(cast(u64)last_idx, level), base=16),
                            formatInt(contig_start, base=16), formatInt(last_end, base=16)
                        );
                        number_contiguous = 0;
                    }
                    contig_start = address(it);
                    contig_start_idx = it_index;
                }
                last_end = address(it);
                last_idx = it_index;
                last_attrib = attributes(it);
                number_contiguous += 1;

            } else {
                number_contiguous = 0;

                indent(1);

                if address(it) == cast(u64)pt_paddr {
                    print("idx % - %(recursive)\n", formatInt(it_index, minimum_digits = 3), formatInt(attributes(it), base=16));
                } else {
                    print("idx % - %", formatInt(it_index, minimum_digits = 3), formatInt(attributes(it), base=16));
                    dump_page_table(xx address(it), level - 1, last_address=last_address | table_index_address(cast(u64)it_index, level), is_huge(it));
                }

            }
        }


        if number_contiguous > 0 {
            indent(1);
            print("idx %-% : % : VaAddr Range 0x% - 0x% : PhAddr Range 0x% - 0x%\n",
                formatInt(contig_start_idx, minimum_digits=3), last_idx,
                formatInt(last_attrib, base=16),
                formatInt(last_address | table_index_address(cast(u64)contig_start_idx, level), base=16), formatInt(last_address | table_index_address(cast(u64)last_idx, level), base=16),
                formatInt(contig_start, base=16), formatInt(last_end, base=16)
            );
            number_contiguous = 0;
        }
    }
}

// #scope_file
physical_allocator_memory_map_index: u64 = 0;
physical_allocator_memory_map_offset: u64 = 0;
// #scope_export

copy_old_allocations :: () {
    uefi :: #import "UEFI";
    map := uefi.get_memory_map();
    i: u64 = 0;
    while i <= physical_allocator_memory_map_index {
        defer i += 1;
        if !uefi.is_usable(*map[i]) continue;

        phaddr := map[i].physical_address;
        vaddr := map[i].virtual_address;
        if vaddr == 0 vaddr = phaddr;
        map_address_range(vaddr, phaddr, map[i].size, writable=true, executable=true);
        if vaddr >= 0x40000000 return;
    }
}

allocate_phsyical_pages :: (page_count: u64) -> u64 {
    uefi :: #import "UEFI";
    map := uefi.get_memory_map();

    while physical_allocator_memory_map_index < cast(u64)map.count && (
        physical_allocator_memory_map_offset + page_count > map[physical_allocator_memory_map_index].size
        || !uefi.is_usable(*map[physical_allocator_memory_map_index])
    ) {
        physical_allocator_memory_map_index += 1;
        physical_allocator_memory_map_offset = 0;

        // if physical_allocator_memory_map_index < cast(u64)map.count uefi.is_usable(*map[physical_allocator_memory_map_index]) continue;
    }

    if physical_allocator_memory_map_index >= cast(u64)map.count return 0;


    offset := physical_allocator_memory_map_offset;
    // print("idx: %, count: %, available: %, offset: %\r\n", physical_allocator_memory_map_index, page_count, map[physical_allocator_memory_map_index].size, offset);
    physical_allocator_memory_map_offset += page_count;

    return map[physical_allocator_memory_map_index].physical_address + offset * 4096;
}

#if ACTUAL_OS == .UEFI {

identity_allocate_pages :: (page_count: u64, writable := false, executable := false, zero := false) -> u64 {
    r := true;
    phaddr := allocate_phsyical_pages(page_count);
    if get_active_page_table() == *root_page_table {
        map_address_range(phaddr, phaddr, page_count, writable=writable, executable);
    }
    memset(cast(*void)phaddr, 0, cast(s64)page_count * 4096);
    return phaddr;
}

page_allocator_proc :: (mode: Allocator_Mode, requested_size: s64, old_size: s64, old_memory: *void, allocator_data: *void) -> *void {
    if #complete mode == {
        case .FREE;
            return null;
        case .RESIZE; #through;
        case .ALLOCATE;
            result := identity_allocate_pages((cast(u64)requested_size + 4096 - 1) / 4096, writable=true, executable=true);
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
}

CAPS_VERSION_STRING :: "paging";

#scope_file
#import "Basic";