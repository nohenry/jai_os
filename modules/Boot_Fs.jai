
Boot_Image_Header :: struct {
    magic: u32 = 0x1fa789ab;
    file_count: u32;
    reserved: [8]u8;
} #no_padding

File_Header :: struct {
    name: [16]u8;
    offset: u64;
    size: u64;
} #no_padding

Input_File :: struct {
    name: string;
    data: []u8;
}

Boot_Image :: struct {
    data: []u8;
}

create_boot_image :: (input_files: []Input_File) -> []u8 {
    total_size := size_of(Boot_Image_Header) + size_of(File_Header) * input_files.count;
    for input_files {
        total_size = align_forward(total_size, 4096);
        total_size += it.data.count;
    }

    data: [..]u8;
    array_resize(*data, total_size);
    data_offset: u64 = 0;

    header := Boot_Image_Header.{ file_count = cast(u32)input_files.count };
    memcpy(*data[data_offset], *header, size_of(Boot_Image_Header));
    data_offset += size_of(Boot_Image_Header);

    file_data_offset := size_of(Boot_Image_Header) + size_of(File_Header) * input_files.count;
    for input_files {
        file_data_offset = align_forward(file_data_offset, 4096);

        file_header := File_Header.{offset = cast(u64)file_data_offset, size = cast(u64)it.data.count};
        name_len := it.name.count;
        assert(name_len <= file_header.name.count);

        memcpy(*file_header.name, it.name.data, name_len); // file header is zero inited, so already null terminated

        memcpy(*data[data_offset], *file_header, size_of(File_Header));
        memcpy(*data[file_data_offset], it.data.data, it.data.count);
        data_offset += size_of(File_Header);
        file_data_offset += it.data.count;
    }

    return data;
}


for_expansion :: (boot_image: *Boot_Image, body: Code, flags: For_Flags) #expand {
    boot_image_header := cast(*Boot_Image_Header)boot_image.data.data;
    if boot_image_header.file_count {
        offset := cast(*File_Header)(boot_image.data.data + size_of(Boot_Image_Header));
        for `it_index: 0..boot_image_header.file_count - 1 {
            name_len := c_style_strlen(offset[it_index].name.data);
            `it := Input_File.{ name = .{name_len, offset[it_index].name.data}, data = .{ cast(s64)offset[it_index].size, boot_image.data.data + offset[it_index].offset } };
            #insert body;
        }
    }
}

c_style_strlen :: (str: *u8, max_n: s64) -> s64 #no_context {
    n := 0;
    while str[n] && n < max_n { n += 1; }
    return n;
}

#if ACTUAL_OS == .UEFI {
    uefi :: #import "UEFI";
    #import "File";

    load_boot_image :: () -> Boot_Image {
        file_data, success := read_entire_file("efi\\boot\\bootimg");
        return .{ .{ file_data.count, file_data.data } };
    }
}

#scope_file
#import "Basic";