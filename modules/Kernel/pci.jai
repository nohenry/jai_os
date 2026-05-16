
CONFIG_ADDRESS :: 0xCF8;
CONFIG_DATA    :: 0xCFC;

PCI_VENDOR_ID       :: 0x00;
PCI_DEVICE_ID       :: 0x02;
PCI_COMMAND         :: 0x04;
PCI_STATUS          :: 0x06;
PCI_REVISION_ID     :: 0x08;
PCI_PROG_IF         :: 0x09;
PCI_SUBCLASS        :: 0x0a;
PCI_CLASS           :: 0x0b;
PCI_CACHE_LINE_SIZE :: 0x0c;
PCI_LATENCY_TIMER   :: 0x0d;
PCI_HEADER_TYPE     :: 0x0d;
PCI_BIST            :: 0x0d;
PCI_BAR0            :: 0x10;
PCI_BAR1            :: 0x14;
PCI_BAR2            :: 0x18;
PCI_BAR3            :: 0x1c;
PCI_BAR4            :: 0x20;
PCI_BAR5            :: 0x24;
PCI_SUBSYSTEM_VENDOR_ID :: 0x2c;
PCI_SUBSYSTEM_ID        :: 0x2e;
PCI_EXPANSION_ROM       :: 0x30;
PCI_CAPABILITIES        :: 0x34;
PCI_INTERRUPT_LINE      :: 0x3c;
PCI_INTERRUPT_PIN       :: 0x3d;

address :: (device: *Pci_Device, bar_index: u32) -> u64 {
    bar := device.header_type_0.bar[bar_index];
    if bar & 0b110 == 0b100 {
        assert(bar_index + 1 < device.header_type_0.bar.count);
        return (cast(u64)device.header_type_0.bar[bar_index + 1]) << 32 + bar & 0xFFFFFFF0;
    } else {
        return bar & 0xFFFFFFF0;
    }
}

size :: inline (device: *Pci_Device, bar_index: u32) -> u64 {
    assert(bar_index <= 5);
    // saved := pci_read_device(device.bus, device.device, 0, 0x4 + bar_index);
    // pci_write_device(device.bus, device.device, 0, 0x4 + bar_index, 0xFFFFFFFF);
    // result := ~pci_read_device(device.bus, device.device, 0, 0x4 + bar_index) + 1;
    // pci_write_device(device.bus, device.device, 0, 0x4 + bar_index, saved);
    saved := device.header_type_0.bar[bar_index];
    device.header_type_0.bar[bar_index] = 0xFFFFFFFF;
    result := ~device.header_type_0.bar[bar_index] + 1;
    device.header_type_0.bar[bar_index] = saved;

    return result;
}

Pci_Header :: struct {
    vendor_id: u16 #align 4;
    device_id: u16;
    command: u16;
    status: u16;
    revision: u8;
    prog_if: u8;
    subclass: u8;
    class: u8;
    cache_line_size: u8;
    latency: u8;
    header_type: u8;
    bist: u8;
}

Pci_Header_Type_0 :: struct {
    #as using header: Pci_Header;
    bar: [6]u32;
    cardbus_ptr: u32;
    subsystem_vendor_id: u16;
    subsystem_id: u16;
    expansion_rom: u32;
    capabilities: u8;
    res0: [3]u8;
    res: u32;
    interrupt_line: u8;
    interrupt_pin : u8;
    min_grant   : u8;
    max_latency : u8;
}

Pci_Device :: struct {
    union {
        header       : *Pci_Header;
        header_type_0: *Pci_Header_Type_0;
    };

    bar_mapping: [6]u64;

    bus: u8;
    device: u8;
}

pci_get_bar :: inline (pci_device: *Pci_Device, bar_index: u8) -> u64 {
    if pci_device.bar_mapping[bar_index] return pci_device.bar_mapping[bar_index];
    bar_address := address(pci_device, bar_index);
    if pci_device.header_type_0.bar[bar_index] & 1 {
        // io
        return bar_address;
    }
    bar_size := size(pci_device, bar_index);
    pci_device.bar_mapping[bar_index] = cast(u64)virtual_heap_allocate_pages(cast(*void)bar_address, cast(s64)bar_size);
    return pci_device.bar_mapping[bar_index];
}

// 27-0
MCFG_SPACE_RANGE :: 1 << 28;
pci_mcfg_base: u64;

pci_config :: inline (bus: u64, device: u64, function: u64) -> *Pci_Header {
    address := pci_mcfg_base + (((bus & 0xFF) << 20) | ((device & 0x3F) << 15) | ((function & 0x7) << 12));
    return cast(*Pci_Header)address;
}

// pci_read_device :: inline (bus: u32, device: u32, function: u32, register: u32) -> u32 {
//     address := ((bus & 0xFF) << 16) | ((device & 0x1F) << 11) | ((function & 0x7) << 8) | (register << 2) | 0x80000000;
//     out(CONFIG_ADDRESS, address);

//     result := in(CONFIG_DATA, u32);
//     return result;
// }

// pci_read_device :: inline (bus: u32, device: u32, function: u32, offset: u32, $T: Type) -> T {
//     address := ((bus & 0xFF) << 16) | ((device & 0x1F) << 11) | ((function & 0x7) << 8) | (offset & 0xFC) | 0x80000000;
//     out(CONFIG_ADDRESS, address);

//     result := in(CONFIG_DATA, u32);
//     #import "Sloppy_Math";
//     return cast,trunc(T)(result >> ((offset & 2) * 8));
// }

// pci_write_device :: inline (bus: u32, device: u32, function: u32, register: u32, value: u32) {
//     address := ((bus & 0xFF) << 16) | ((device & 0x1F) << 11) | ((function & 0x7) << 8) | (register << 2) | 0x80000000;
//     out(CONFIG_ADDRESS, address);
//     out(CONFIG_DATA, value);
// }

pci_device_exists :: inline (bus: u32, device: u32, function: u32) -> bool {
    cfg := pci_config(bus, device, function);
    if cfg.vendor_id == 0xFFFF return false;
    return true;
}

// pci_read_header :: inline (bus: u32, device: u32, function: u32, $T := Pci_Header) -> T {
//     result: T = ---;
//     r := cast(*u32)*result;
//     dword_count := align_forward(size_of(T), 4) / 4;
//     i : u32 = 0;
//     while i < dword_count {
//         defer i += 1;
//         r[i] = pci_read_device(bus, device, function, register=i);
//     }
//     return result;
// }

pci_enumerate_capabilities :: (device: *Pci_Device, body: Code) #expand {
    ptr := device.header_type_0.capabilities;
    base := cast(*void)device.header;

    while ptr != 0 {
        defer ptr = (cast(*u8)(base + ptr + 1)).*;
        id := (cast(*u8)(base + ptr)).*;

        `it_index := id;
        `it := cast(*void)(base + ptr);
        #insert body;
    }
}

pci_enumerate :: (body: Code) #expand {
    for bus: 0..255 {
        for device: 0..31 {
            if !pci_device_exists(cast(u32)bus, cast(u32)device, 0) continue;

            {
                `it := Pci_Device.{ bus=cast(u8)bus, device=cast(u8)device };
                `it.header = pci_config(cast(u64)bus, cast(u64)device, 0);
                #insert body;
            }
        }
    }
}

init_pci :: () {
    #import "UEFI";
    mcfg := find_table(Mcfg);

    for entries(mcfg) {
        // @TODO: need to support more of these
        pci_mcfg_base = it.address;
        break;
    }
    pci_mcfg_base = cast(u64)virtual_heap_allocate_pages(cast(*void)pci_mcfg_base, MCFG_SPACE_RANGE);

    pci_enumerate(#code {
        print("vendor: %, device: %\n", it.header.vendor_id, it.header.device_id);
        #import "Gpu";
        if it.header.vendor_id == 0x1af4 && it.header.device_id == 0x1050 {
            do_virtio_stuff(it);
        }
        if it.header.vendor_id == 0x1af4 && it.header.device_id == 0x1052 {
            do_virtio_input_stuff(*it);
        }
        if it.header.vendor_id == 0x1b36 && it.header.device_id == 0x0100 {
            do_qxl_stuff(it);
        }
        // if it.header.vendor_id == 0x1234 && it.header.device_id == 0x1111 {
        //     print("Found QEMU vga\n");
        //     do_qemu_stuff(it);
        // }
    });
}

VBE_DISPI_INDEX_ID          :: 0;
VBE_DISPI_INDEX_XRES        :: 1;
VBE_DISPI_INDEX_YRES        :: 2;
VBE_DISPI_INDEX_BPP         :: 3;
VBE_DISPI_INDEX_ENABLE      :: 4;
VBE_DISPI_INDEX_BANK        :: 5;
VBE_DISPI_INDEX_VIRT_WIDTH  :: 6;
VBE_DISPI_INDEX_VIRT_HEIGHT :: 7;
VBE_DISPI_INDEX_X_OFFSET    :: 8;
VBE_DISPI_INDEX_Y_OFFSET    :: 9;

do_qemu_stuff :: (device: Pci_Device) {
    mmio := cast(*u16)(device.header_type_0.bar[2] + 0x500);


    mmio[VBE_DISPI_INDEX_ENABLE] = 0;        // disable first
    mmio[VBE_DISPI_INDEX_XRES] = 1280;
    mmio[VBE_DISPI_INDEX_YRES] = 720;
    mmio[VBE_DISPI_INDEX_BPP] = 32;
    mmio[VBE_DISPI_INDEX_ENABLE] = 0x41;     // enable + LFB
    mmio[VBE_DISPI_INDEX_VIRT_WIDTH] = 80;
    mmio[VBE_DISPI_INDEX_VIRT_HEIGHT] = 720;


    width := 1280;
    height := 720;

    {
        fb := cast(*u8)(device.header_type_0.bar[0]);
        y := 0;
        pitch := width * 4;
        while y < height {
            defer y += 1;
            x := 0;
            while x < pitch {
                defer x += 4;
                fb[y * pitch + x + 0] = 255;
                fb[y * pitch + x + 1] = 0;
                fb[y * pitch + x + 2] = 0;
                fb[y * pitch + x + 3] = 255;
            }
        }
    }

    // for 0..9 {
    //     print("mmio %: %\n", it, mmio[it]);
    // }

    // print("be %\n", (device.header_type_0.bar[2] + 0x5000));
}
