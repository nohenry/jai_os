

Idt_Entry :: struct {
	isr_low    : u16;  // The lower 16 bits of the ISR's address
	kernel_cs  : u16;  // The GDT segment selector that the CPU will load into CS before calling the ISR
	ist        : u8;   // The IST in the TSS that the CPU will load into RSP; set to zero for now
	attributes : u8;   // Type and attributes
	isr_mid    : u16;  // The higher 16 bits of the lower 32 bits of the ISR's address
	isr_high   : u32;  // The higher 32 bits of the ISR's address
	reserved   : u32;  // Set to zero
} #no_padding;

idt_entry :: inline (isr: () -> void #c_call, for_exception: bool) -> Idt_Entry {
    addr := cast(u64)cast(*void)isr;
    entry := Idt_Entry.{
        isr_low = cast,no_check(u16)addr & 0xFFFF,
        isr_mid = cast,no_check(u16)(addr >> 16) & 0xFFFF,
        isr_high = cast,no_check(u32) addr >> 32,
        kernel_cs = GDT_CODE_SELECTOR,
        ist = 0,
        attributes = ifx for_exception then cast(u8)0x8F else cast(u8)0x8E,
    };
    return entry;
}

Idt :: struct {
    entries: [256]Idt_Entry;
}

Common_Cpu_Frame :: struct {
    rax: u64;
    rcx: u64;
    rdx: u64;
    r8: u64;
    r9: u64;
    r10: u64;
    r11: u64;
}

Isr_Frame :: struct {
    using frame: Common_Cpu_Frame;
    return_rip: u64;
    cs: u64;
    flags: u64;
    rsp: u64;
    ss: u64;
}

irg_handlers: [16]();

register_irq_handler :: inline (irq: u32, handler: ()) {
    irg_handlers[irq] = handler;
}

#program_export
root_isr :: (vector: u64) #c_call {
    push_context default_context {
        if vector >= 0x20 {
            if irg_handlers[vector - 0x20] != null {
                irg_handlers[vector - 0x20]();
            } else {
                print("interrupt: v=%\n", formatInt(vector, base=16));
            }
            pic_eoi(vector - 0x20);
        } else {
            while true { #asm {pause;}; }
        }
    }
}

#program_export
root_err_isr :: (ptr: *Isr_Frame, vector: u64, error: u64) #c_call {
    push_context default_context {
        print("interrupt: v=%, e=%\n", formatInt(vector, base=16), formatInt(error, base=16, minimum_digits=4));
        // serial_send("heljsdlkfdsf\n");
        while true { #asm {pause;}; }
    }
}

empty_handler :: () #c_call {
    // while true { #asm {pause;}; }
}

GDT_CODE_DESCRIPTOR      :: 0x00af9a00;
GDT_DATA_DESCRIPTOR      :: 0x00af9300;
GDT_USER_CODE_DESCRIPTOR :: 0x00affa00;
GDT_USER_DATA_DESCRIPTOR :: 0x00aff300;
GDT_TSS_DESCRIPTOR       :: 0x00208900;

GDT_CODE_SELECTOR :: 0x8;
GDT_DATA_SELECTOR :: 0x10;
GDT_USER_DATA_SELECTOR :: 0x20;
GDT_USER_CODE_SELECTOR :: 0x28;
GDT_TSS_SELECTOR :: 0x30;

Gdt :: struct {
    zero: u64 = 0;
    code: u64 = 0x0000ffff | (GDT_CODE_DESCRIPTOR << 32);
    data: u64 = 0x0000ffff | (GDT_DATA_DESCRIPTOR << 32);
    zero_user: u64 = 0;
    user_data: u64 = 0x0000ffff | (GDT_USER_DATA_DESCRIPTOR << 32);
    user_code: u64 = 0x0000ffff | (GDT_USER_CODE_DESCRIPTOR << 32);
    tss_low: u64 = GDT_TSS_DESCRIPTOR << 32;
    tss_high: u64 = 0;
}

idt: Idt;
idt_descriptor: struct {
    size: u16 = size_of(Idt) - 1;
    offset: *Idt #align 2;
} = .{};
gdt: Gdt;
gdt_descriptor: struct {
    size: u16 = size_of(Gdt) - 1;
    offset: *Gdt #align 2;
} = .{};
tss: Tss;

load_idt :: () {
    // idt_descriptor.offset = lookup_address(*idt);
    idt_descriptor.offset = *idt;

    // empty_entry := idt_entry(empty_handler, false);
    // for * idt.entries it.* = empty_entry;

    for 0..31 {
        idt.entries[it] = idt_entry(isr_stubs[it], true);
    }
    for 31..255 {
        idt.entries[it] = idt_entry(isr_stubs[it], false);
    }

    load_idt(lookup_address(*idt_descriptor));
    // load_idt(*idt_descriptor));

    // #asm {sti;};
}

load_gdt :: () {
    gdt_descriptor.offset = *gdt;
    gdt.tss_low |= (size_of(Tss) & 0xFFFF) - 1;

    addr := cast(u64)*tss;
    gdt.tss_low |= (addr & 0xFFFFFF) << 16;
    addr >>= 24;
    gdt.tss_low |= (addr & 0xFF) << 56;
    addr >>= 8;
    gdt.tss_high |= (addr & 0xFFFFFFFF);

    rsp := read_rsp();
    tss.rsp[0] = rsp;
    tss.ist[0] = rsp;

    load_gdt(lookup_address(*gdt_descriptor));
    load_selectors(GDT_DATA_SELECTOR, GDT_CODE_SELECTOR, GDT_TSS_SELECTOR);
}

Tss :: struct {
    reserved1: u32;
    rsp: [3]u64 #align 4;
    reserved2: u64 #align 4;
    ist: [7]u64 #align 4;
    reserved3: [3]u32;
}

#run {
    #import "Basic";
    assert(size_of(Tss) == 0x68);
}