
Xsdp :: struct {
    signature: [8]u8;
    checksum: u8;
    oem_id: [6]u8;
    revision: u8;
    rsdt_address: u32;

    length: u32;
    xsdt_address: *Acpi_Header;
    extended_checksum: u8;
}

Acpi_Header :: struct {
    signature: [4]u8;
    length: u32;
    revision: u8;
    checksum: u8;
    oem_id: [6]u8;
    oem_table_id: [8]u8;
    oem_revision: u32;
    creator_id: u32;
    creator_revision: u32;
}

to_string :: (array: *[$N]u8) -> string {
    count := 0;
    for array.* {
        if it == 0 break;
        count += 1;
    }

    return .{ count, array.data };
}

global_xsdp: *Xsdp;
global_xsdt: *Acpi_Header;

init_acpi :: (xsdp_physical: *Xsdp, xsdt_physical: *Acpi_Header) {
    global_xsdt = virtual_heap_allocate_pages(xsdt_physical, size_of(Acpi_Header));
    assert(to_string(*global_xsdt.signature) == "XSDT");
    global_xsdt = virtual_heap_reallocate_pages(global_xsdt, xsdt_physical, global_xsdt.length);
    assert(to_string(*global_xsdt.signature) == "XSDT");
}

find_table :: ($T: Type) -> *T {
    entries := (global_xsdt.length - size_of(Acpi_Header)) / 8;
    i := 0;
    entries_ptr := cast(**Acpi_Header)(global_xsdt + 1);
    while i < entries {
        defer i += 1;

        phys_entry := entries_ptr[i];
        entry: *Acpi_Header = virtual_heap_allocate_pages(phys_entry, size_of(Acpi_Header));
        entry = virtual_heap_reallocate_pages(entry, phys_entry, entry.length);

        if (cast(*u32)*entry.signature).* == cast(u32)T.sig {
            return cast(*T)entry;
        }
    }
    return null;
}

Signature :: enum u32 {
    // MCFG :: 0x4D434647;
    MCFG :: 0x4746434D;
}

Mcfg :: struct {
    sig :: Signature.MCFG;
    #as using header: Acpi_Header;
    res0: u32;
    res1: u32;
}

entries :: inline (mcfg: *Mcfg) -> []Mcfg_Entry {
    entries_ptr := cast(*Mcfg_Entry)(mcfg + 1);
    entries_count := (mcfg.length - size_of(Mcfg)) / size_of(Mcfg_Entry);
    return .{ entries_count, entries_ptr };
}

Mcfg_Entry :: struct {
    address: u64 #align 4;
    segment_group: u16;
    start_bus: u8;
    end_bus: u8;
    res: u32;
}

offset_of :: ($T: Type, $member: string) -> int {
    for type_info(T).members {
        if it.name == member return it.offset_in_bytes;
    }

    assert(false, "Type '%' does not have member '%'", T, member);
    return -1;
}

#run {
    assert(size_of(Mcfg_Entry) == 16);
    assert(size_of(Mcfg) == 44);
    #import "Basic";
}