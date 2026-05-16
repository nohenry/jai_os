#scope_export

// OS_UEFI :: false;

Handle :: *void;
Table_Header :: struct {
    signature: u64;
    revision: u32;
    size: u32;
    crc: u32;
    res: u32;
}

Status :: enum u32 {
    SUCCESS               :: 0;
    LOAD_ERROR            :: 1;
    INVALID_PARAMETER     :: 2;
    UNSUPPORTED           :: 3;
    BAD_BUFFER_SIZE       :: 4;
    BUFFER_TOO_SMALL      :: 5;
    NOT_READY             :: 6;
    DEVICE_ERROR          :: 7;
    WRITE_PROTECTED       :: 8;
    OUT_OF_RESOURCES      :: 9;
    VOLUME_CORRUPTED      :: 10;
    VOLUME_FULL           :: 11;
    NO_MEDIA              :: 12;
    MEDIA_CHANGED         :: 13;
    NOT_FOUND             :: 14;
    ACCESS_DENIED         :: 15;
    NO_RESPONSE           :: 16;
    NO_MAPPING            :: 17;
    TIMEOUT               :: 18;
    NOT_STARTED           :: 19;
    ALREADY_STARTED       :: 20;
    ABORTED               :: 21;
    ICMP_ERROR            :: 22;
    TFTP_ERROR            :: 23;
    PROTOCOL_ERROR        :: 24;
    INCOMPATIBLE_VERSION  :: 25;
    SECURITY_VIOLATION    :: 26;
    CRC_ERROR             :: 27;
    END_OF_MEDIA          :: 28;
    END_OF_FILE           :: 31;
    INVALID_LANGUAGE      :: 32;
}

System_Table :: struct {
    header: Table_Header;
    vendor: *u16;
    revision: u32;
    console_in_handle: Handle;
    console_in: *u8;
    console_out_handle: Handle;
    console_out: *SimpleTextOutputProtocol;
    console_error_handle: Handle;
    console_error: *u8;
    runtime_services: *Runtime_Services;
    boot_services: *Boot_Services;
    configuration_entry_count: u64;
    configuration_table: *Configuration_Table;
}

configuration_entries :: inline () -> []Configuration_Table {
    return .{ cast(s64)system_table.configuration_entry_count, system_table.configuration_table };
}

find_xsdp :: () -> *void {
    for configuration_entries() {
        if it.guid == ACPI_20_ID {
            return it.ptr;
        }
    }
    return null;
}

Configuration_Table :: struct {
    guid: GUID;
    ptr: *void;
}

Runtime_Services :: struct {
    header: Table_Header;

    /*
    Time services
    */
    get_time: Handle;
    set_time: Handle;
    get_wakeup_time: Handle;
    set_wakeup_time: Handle;

    /*
    Virtual Memory services
    */
    set_virtual_address_map: (map_size: u64, entry_size: u64, version: u32, map_ptr: *Memory_Descriptor) -> u64 #c_call;
    convert_pointer: () -> u64 #c_call;
}

Memory_Descriptor :: struct {
    memory_type      : Memory_Type;
    physical_address : u64;
    virtual_address  : u64;
    size             : u64;
    attributes       : u64;
    r1               : u64;
}

is_usable :: inline (descriptor: *Memory_Descriptor) -> bool {
    if descriptor.memory_type == {
        case .Conventional;
            return true;
        case;
            return false;
    }
}

Memory_Type :: enum {
    Reserved;
    LoaderCode;
    LoaderData;
    BootServicesCode;
    BootServicesData;
    RuntimeServicesCode;
    RuntimeServicesData;
    Conventional;
    Unusable;
    ACPIReclaim;
    ACPINVS;
    MemoryMappedIO;
    MemoryMappedIOPortSpace;
    PalCode;
    PersistentMemory;
    MaxMemoryType;
}

Allocation_Type :: enum {
    AllocateAnyPages;
    AllocateMaxAddress;
    AllocateAddress;
}

OPEN_PROTOCOL_BY_HANDLE_PROTOCOL :: 0x01;
Boot_Services :: struct {
    header: Table_Header;

    /*
    Task Priority Services
    */
    raise_tpl: Handle;
    restore_tple: Handle;

    /*
    Memory Services
     */
    allocate_pages: (type: Allocation_Type, memory_type: Memory_Type, page_count: u64, ptr: **void) -> u64 #c_call;
    free_pages: (ptr: *void, page_count: u64) -> u64 #c_call;
    get_memory_map: (size: *u64, descriptors: *u8, key: *u64, memory_descriptor_size: *u64, memory_descriptor_version: *u32) -> Status #c_call;
    allocate_pool: (memory_type: Memory_Type, size: u64, ptr: **void) -> u64 #c_call;
    free_pool: (ptr: *void) -> u64 #c_call;

    /*
    Event & Timer Services
     */
    create_event: Handle;
    set_timer: Handle;
    wait_for_event: Handle;
    signal_event: Handle;
    close_event: Handle;
    check_event: Handle;

    /*
    Protocol Handler Services
     */
    install_protocol_interface: Handle;
    reinstall_protocol_interface: Handle;
    uninstall_protocol_interface: Handle;
    handle_protocol: (handle: Handle, guid: *GUID, protocol: **void) -> u64 #c_call;
    reserved: u64;
    register_protocol_notify: Handle;
    locate_handle: Handle;
    locate_device_path: Handle;
    install_configuration_table: Handle;

    /*
    Image services
     */
    image_load: () -> void #c_call;
    start_image: Handle;
    exit: (image_handle: Handle, status: Status, exit_data_size: u32, exit_data: *u16) -> Status #c_call;
    image_unload: Handle;
    exit_boot_services: (handle: Handle, key: u64) -> Status #c_call;

    /*
    Miscellaneaous Services
    */
    get_next_monotonic_count: Handle;
    stall: Handle;
    set_watchdog_timer: (timeout: u64, watchdog_code: u64, idk: u64, idk1: *u16) -> u64 #c_call;

    /*
    Driver Support Services
    */
    connect_controller: Handle;
    disconnect_controller: Handle;

    open_protocol: (device_handle: Handle, guid: *GUID, ptr: **void, image_handle: Handle, other_handle: Handle = null, flags: u32 = 1) -> Status #c_call;
    close_protocol: Handle;
    open_protocol_info: Handle;

    protocols_per_handle: Handle;
    locate_handle_buffer: Handle;
    locate_protocol: (guid: *GUID, idk: *void, ptr: **void) -> Status #c_call;
}


memory_map_descriptors: [1024]Memory_Descriptor;
memory_map: []Memory_Descriptor;
get_memory_map :: () -> []Memory_Descriptor {
    if memory_map.data return memory_map;

    size: u64 = size_of(type_of(memory_map_descriptors));
    key: u64 = 0;
    mdesc_size: u64 = 0;
    mdesc_version: u32 = 0;

    status := system_table.boot_services.get_memory_map(
        *size,
        xx memory_map_descriptors.data,
        *key,
        *mdesc_size,
        *mdesc_version,
    );
    if status != .SUCCESS {
        log_error("uefi: get memory map failed: %\n", status);
        return .{};
    }

    assert(mdesc_size == size_of(Memory_Descriptor));
    // print("here % \n", key);

    // k := key;
    // h := image_handle;
    // #asm { mov a: gpr === 12, k; };
    // #asm { mov b: gpr === 13, h; };

    // status = system_table.boot_services.exit_boot_services(image_handle, key);
    // if status != .SUCCESS {
    //     log_error("uefi: exiting boot services failed: %\n", status);
    //     return .{};
    // }

    // print("Hre\n");

    
    memory_map = .{
        cast(s64)size / size_of(Memory_Descriptor),
        memory_map_descriptors.data
    };
    return memory_map;
}

SimpleTextOutputProtocol :: struct {
    reset: (Self: *SimpleTextOutputProtocol) -> void #c_call;
    output_string: (Self: *SimpleTextOutputProtocol, str: *u16) -> void #c_call;
    test_string: (Self: *SimpleTextOutputProtocol) -> void #c_call;
    query_mode: (Self: *SimpleTextOutputProtocol) -> void #c_call;
    set_mode: (Self: *SimpleTextOutputProtocol) -> void #c_call;
    set_attribute: (Self: *SimpleTextOutputProtocol) -> void #c_call;
    clear_screen: (Self: *SimpleTextOutputProtocol) -> void #c_call;
    set_cursor_position: (Self: *SimpleTextOutputProtocol) -> void #c_call;
    enable_cursor: (Self: *SimpleTextOutputProtocol) -> void #c_call;
    mode: *void;
}

Loaded_Image :: struct {
    revision: u32;
    parent_handle: Handle;
    system_table: *System_Table;

    device_handle: Handle;
    file_path: Handle;
    reserved: *void;

    load_options_size: u32;
    load_options: *void;

    image_base: *void;
    image_size: u64;
    image_code_type: Memory_Type;
    image_data_type: Memory_Type;
    unload: Handle;
}

File_IO_Interface :: struct {
    revision: u64;
    open_volume: (self: *File_IO_Interface, file_protocol: **File_Protocol) -> Status #c_call;
}

File_Protocol :: struct {
    revision     : u64;
    open         : (self: *File_Protocol, out_protocol: **File_Protocol, path: *u16, file_mode: File_Mode, file_attributes: File_Attributes) -> Status #c_call;
    close        : (self: *File_Protocol) -> Status #c_call;
    delete       : (self: *File_Protocol) -> Status #c_call;
    read         : (self: *File_Protocol, out_size: *u64, out_data: *u8) -> Status #c_call;
    write        : (self: *File_Protocol) -> Status #c_call;
    get_position : (self: *File_Protocol) -> Status #c_call;
    set_position : (self: *File_Protocol, position: u64) -> Status #c_call;
    get_info     : (self: *File_Protocol, guid: *GUID, file_info_size: *u64, file_info: *File_Info) -> Status #c_call;
}

File_Info :: struct {
    size              : u64;
    file_size         : u64;
    physical_size     : u64;
    create_time       : Time;
    last_access_time  : Time;
    modification_time : Time;
    attribute         : u64;
    file_name         : [10]u16;
}

File_Mode :: enum_flags u64 {
    READ   :: 0x0000000000000001;
    WRITE  :: 0x0000000000000002;
    CREATE :: 0x8000000000000000;
}

File_Attributes :: enum_flags u64 {
    READ_ONLY  :: 0x0000000000000001;
    HIDDEN     :: 0x0000000000000002;
    SYSTEM     :: 0x0000000000000004;
    RESERVED   :: 0x0000000000000008;
    DIRECTORY  :: 0x0000000000000010;
    ARCHIVE    :: 0x0000000000000020;
    VALID_ATTR :: 0x0000000000000037;
}

Time :: struct {
    year       : u16;
    month      : u8;
    day        : u8;
    hour       : u8;
    minute     : u8;
    second     : u8;
    pad1       : u8;
    nanosecond : u32;
    time_zone  : s16;
    daylight   : u8;
    pad2       : u8;
} #no_padding

get_image_base :: () -> *void {
    loaded_image: *Loaded_Image;
    if system_table.boot_services.open_protocol(
        image_handle,
        *LOADED_IMAGE_PROTOCOL,
        xx *loaded_image,
        image_handle,
        null,
        OPEN_PROTOCOL_BY_HANDLE_PROTOCOL,
    ) != .SUCCESS return null;
    return loaded_image.image_base;
}

open_io_volume_root :: () -> *File_Protocol {
    loaded_image: *Loaded_Image;
    if system_table.boot_services.open_protocol(
        image_handle,
        *LOADED_IMAGE_PROTOCOL,
        xx *loaded_image,
        image_handle,
        null,
        OPEN_PROTOCOL_BY_HANDLE_PROTOCOL,
    ) != .SUCCESS return null;


    io_volume: *File_IO_Interface;
    if system_table.boot_services.open_protocol(
        loaded_image.device_handle,
        *SIMPLE_FILE_SYSTEM_PROTOCOL,
        xx *io_volume,
        image_handle,
        null,
        OPEN_PROTOCOL_BY_HANDLE_PROTOCOL,
    ) != .SUCCESS return null;

    result: *File_Protocol;
    if io_volume.open_volume(io_volume, *result) != .SUCCESS {
        return null;
    }

    return result;
}

Graphics_Pixel_Format :: enum u32 {
    RedGreenBlueReserved8BitPerColor;
    BlueGreenRedReserved8BitPerColor;
    BitMask;
    BltOnly;
}

Pixel_Bitmask :: struct {
    RedMask: u32;
    GreenMask: u32;
    BlueMask: u32;
    ReservedMask: u32;
};


Graphics_Mode_Info :: struct {
    version: u32;
    width: u32;
    height: u32;
    pixel_format: Graphics_Pixel_Format;
    pixel_bitmask: Pixel_Bitmask;
    pixels_per_scanline: u32;
};

Graphics_Output_Protcol_Mode :: struct {
    max_mode: u32;
    mode: u32;
    info: *Graphics_Mode_Info;
    size_of_info: u32;
    frame_buffer_base: u64;
    frame_buffer_size: u64;
};

Graphics_Output_Protocol :: struct {
    query_mode: (this: *Graphics_Output_Protocol, mode_number: u32, size_of_info: *u32, modes: **Graphics_Mode_Info) -> Status #c_call;
    set_mode: (this: *Graphics_Output_Protocol, mode_number: u32) -> Status #c_call;
    blt: (this: *Graphics_Output_Protocol, mode_number: u32, size_of_info: *u32, modes: **Graphics_Mode_Info) -> Status #c_call;
    mode: *Graphics_Output_Protcol_Mode;
}

GUID :: struct {
    Data1: u32;
    Data2: u16;
    Data3: u16;
    Data4: [8]u8;
}

operator == :: (a: GUID, b: GUID) -> bool {
    return memcmp(*a, *b, size_of(GUID)) == 0;
}

LOADED_IMAGE_PROTOCOL       :: #run uid("5B1B31A1-9562-11d2-8E3F-00A0C969723B");
RAM_DISK_PROTOCOL           :: #run uid("ab38a0df-6873-44a9-87e6-d4eb56148449");
SIMPLE_FILE_SYSTEM_PROTOCOL :: #run uid("964e5b22-6459-11d2-8e39-00a0c969723b");
RSDP                        :: #run uid("8868E871-E4F1-11D3-BC22-0080C73C8881");
FILE_INFO                   :: #run uid("09576e92-6d3f-11d2-8e39-00a0c969723b");
GRAPHICS_OUTPUT_PROTOCOL    :: #run uid("9042a9de-23dc-4a38-96fb-7aded080516a");
ACPI_20_ID                  :: #run uid("8868e871-e4f1-11d3-bc22-0080c73c8881");

uid :: (str: string) -> GUID {
    id: GUID = ---;

    hex :: (c : int) -> u32 {
        if c >= #char "a" return xx(c - #char "a" + 0xA);
        if c >= #char "A" return xx(c - #char "A" + 0xA);
        if c >= #char "0" return xx(c - #char "0");
        return 1;
    }

    // "00000000-0000-0000-C000-000000000046"

    id.Data1 = (hex(str[0]) << 28) | (hex(str[1]) << 24) | (hex(str[2]) << 20) | (hex(str[3]) << 16) |
               (hex(str[4]) << 12) | (hex(str[5]) <<  8) | (hex(str[6]) <<  4) | (hex(str[7]) <<  0);

    assert(str[8] == #char "-");

    id.Data2 = xx ((hex(str[9]) << 12) | (hex(str[10]) << 8) | (hex(str[11]) << 4) | (hex(str[12]) << 0));

    assert(str[13] == #char "-");

    id.Data3 = xx ((hex(str[14]) << 12) | (hex(str[15]) << 8) | (hex(str[16]) << 4) | (hex(str[17]) << 0));

    assert(str[18] == #char "-");

    id.Data4[0] = xx ((hex(str[19]) << 4) | (hex(str[20]) << 0));
    id.Data4[1] = xx ((hex(str[21]) << 4) | (hex(str[22]) << 0));

    assert(str[23] == #char "-");

    id.Data4[2] = xx ((hex(str[24]) << 4) | (hex(str[25]) << 0));
    id.Data4[3] = xx ((hex(str[26]) << 4) | (hex(str[27]) << 0));
    id.Data4[4] = xx ((hex(str[28]) << 4) | (hex(str[29]) << 0));
    id.Data4[5] = xx ((hex(str[30]) << 4) | (hex(str[31]) << 0));
    id.Data4[6] = xx ((hex(str[32]) << 4) | (hex(str[33]) << 0));
    id.Data4[7] = xx ((hex(str[34]) << 4) | (hex(str[35]) << 0));

    assert(str.count == 36);

    return id;
}

// convert_string_to_utf16 :: (str: string, buffer: *[]u16) -> []u16 {
//     size_needed := 1;
//     for :utf8_iter str {
//         size_needed += 1;
//     }

//     result: []u16;

//     if buffer && buffer.*.count >= size_needed {
//         result = buffer.*;
//     } else {
//         buffer.*, result = .{ size_needed, talloc(size_needed * 2) };
//     }

//     for :utf8_iter str {
//         result[it_index] = cast(u16)it;
//     }
//     result[result.count - 1] = 0;
//         out := u16.[str[0], #char "\r", #char "\n", 0];
//         system_table.console_out.output_string(system_table.console_out, *out[0]);
//         system_table.console_out.output_string(system_table.console_out, result.data);

//     return result;
// }


convert_string_to_utf16 :: (str: string, buffer: *[]u16) -> []u16 {
    size_needed := 1;
    s := str;
    while s.count {
        char, result := utf8_next_character(*s);
        if result != .CONVERSION_OK break;
        size_needed += utf16_length(char);
    }

    result: []u16;

    if buffer && buffer.*.count >= size_needed {
        result = buffer.*;
    } else {
        buffer.*, result = .{ size_needed, talloc(size_needed * 2) };
    }

    utf16_index := 0;
    first: u16;
    s = str;

    while s.count {
        char, status := utf8_next_character(*s);
        if status != .CONVERSION_OK break;

        len := character_utf32_to_utf16(char, result, utf16_index);
        utf16_index += len;
        // result[utf16_index] = cast(u16)char;
        // utf16_index += 1;

    }
    result[utf16_index] = 0;

    return array_view(result, 0, utf16_index);
}

#import "Unicode";
#import "Basic";

// entry :: #library "entry.o";

// image_handle: Handle #elsewhere entry;
// system_table: *System_Table #elsewhere entry;

#program_export
image_handle: Handle;
#program_export
system_table: *System_Table;