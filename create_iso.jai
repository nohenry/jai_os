#import "Basic";
#import "File";
#import "Math";

// ISO 9660 + El Torito UEFI Bootable ISO Creator
// Creates a bootable UEFI ISO image from boot.efi without external tools

SECTOR_SIZE :: 2048;
BOOT_CATALOG_SECTOR :: 19;
ESP_START_SECTOR :: 20;

main :: () {
    print("Creating bootable UEFI ISO from boot.efi...\n");
    
    BOOT_EFI_SOURCE :: "boot.efi";
    OUTPUT_ISO :: "bootable.iso";
    
    // Read boot.efi file
    boot_efi_data, success := read_entire_file(BOOT_EFI_SOURCE);
    if !success {
        log_error("Error: Could not read boot.efi file!\n");
        exit(1);
    }
    
    print("Read boot.efi: % bytes\n", boot_efi_data.count);
    
    // Create ESP (EFI System Partition) image with FAT12 filesystem
    esp_image := create_esp_image(boot_efi_data);
    defer array_free(esp_image);
    
    esp_sectors := (esp_image.count + SECTOR_SIZE - 1) / SECTOR_SIZE;
    print("ESP image size: % bytes (% sectors)\n", esp_image.count, esp_sectors);
    
    // Calculate layout
    root_dir_sector := ESP_START_SECTOR + esp_sectors;
    path_table_sector := root_dir_sector + 2;
    total_sectors := path_table_sector + 4;
    
    // Create ISO image
    iso_data: [..] u8;
    array_reserve(*iso_data, total_sectors * SECTOR_SIZE);
    
    // Sector 0-15: System Area (zeros)
    for 0..15 {
        write_sector(*iso_data, null, SECTOR_SIZE);
    }
    
    // Sector 16: Primary Volume Descriptor
    write_primary_volume_descriptor(*iso_data, total_sectors, 
                                     root_dir_sector, path_table_sector);
    
    // Sector 17: Boot Record Volume Descriptor
    write_boot_record_volume_descriptor(*iso_data);
    
    // Sector 18: Volume Descriptor Set Terminator
    write_volume_descriptor_terminator(*iso_data);
    
    // Sector 19: El Torito Boot Catalog
    write_boot_catalog(*iso_data, ESP_START_SECTOR, esp_sectors);
    
    // Sector 20+: ESP Image (FAT filesystem with EFI files)
    write_data(*iso_data, esp_image.data, esp_image.count);
    pad_to_sector(*iso_data);
    
    // Write root directory
    write_root_directory(*iso_data, ESP_START_SECTOR, esp_image.count);
    
    // Write path tables
    write_path_tables(*iso_data);
    
    // Pad to total size
    while iso_data.count < total_sectors * SECTOR_SIZE {
        array_add(*iso_data, 0);
    }
    
    // Write ISO file
    success = write_entire_file(OUTPUT_ISO, iso_data.data, iso_data.count);
    if !success {
        log_error("Error: Could not write ISO file!\n");
        exit(1);
    }
    
    print("\n=== SUCCESS ===\n");
    print("Created bootable UEFI ISO: %\n", OUTPUT_ISO);
    print("ISO size: % bytes (% sectors)\n", iso_data.count, total_sectors);
    print("You can now test with QEMU or write to a USB drive.\n");
}

create_esp_image :: (boot_efi_data: string) -> [..] u8 {
    // Create a minimal FAT12 filesystem image
    // Size: 2880 KB (like a floppy) - enough for our bootloader
    
    IMAGE_SIZE :: 2880 * 1024;
    BYTES_PER_SECTOR :: 512;
    SECTORS_PER_CLUSTER :: 4;
    RESERVED_SECTORS :: 4;
    NUM_FATS :: 2;
    ROOT_ENTRIES :: 224;
    TOTAL_SECTORS :: IMAGE_SIZE / BYTES_PER_SECTOR;
    SECTORS_PER_FAT :: 20;
    
    image: [..] u8;
    array_resize(*image, IMAGE_SIZE);
    
    // Write FAT12 Boot Sector
    boot_sector: [512] u8;
    
    // Jump instruction
    boot_sector[0] = 0xEB;
    boot_sector[1] = 0x3C;
    boot_sector[2] = 0x90;
    
    // OEM Name
    copy_string_to_buffer(*boot_sector[3], "MSWIN4.1", 8);
    
    // BPB (BIOS Parameter Block)
    write_u16(*boot_sector[11], cast(u16) BYTES_PER_SECTOR);    // Bytes per sector
    boot_sector[13] = SECTORS_PER_CLUSTER;                      // Sectors per cluster
    write_u16(*boot_sector[14], RESERVED_SECTORS);              // Reserved sectors
    boot_sector[16] = NUM_FATS;                                 // Number of FATs
    write_u16(*boot_sector[17], ROOT_ENTRIES);                  // Root entries
    write_u16(*boot_sector[19], cast(u16) TOTAL_SECTORS);       // Total sectors
    boot_sector[21] = 0xF0;                                     // Media descriptor
    write_u16(*boot_sector[22], SECTORS_PER_FAT);               // Sectors per FAT
    write_u16(*boot_sector[24], 32);                            // Sectors per track
    write_u16(*boot_sector[26], 64);                            // Number of heads
    
    // Boot signature
    boot_sector[510] = 0x55;
    boot_sector[511] = 0xAA;
    
    memcpy(image.data, boot_sector.data, 512);
    
    // FAT1 starts at sector 1
    fat_offset := RESERVED_SECTORS * BYTES_PER_SECTOR;
    image[fat_offset + 0] = 0xF0;  // Media descriptor
    image[fat_offset + 1] = 0xFF;
    image[fat_offset + 2] = 0xFF;
    
    // Calculate directory structure
    root_dir_offset := (RESERVED_SECTORS + NUM_FATS * SECTORS_PER_FAT) * BYTES_PER_SECTOR;
    root_dir_sectors := (ROOT_ENTRIES * 32 + BYTES_PER_SECTOR - 1) / BYTES_PER_SECTOR;
    data_offset := root_dir_offset + root_dir_sectors * BYTES_PER_SECTOR;
    
    // Create directory entries in root
    // Entry 0: EFI directory
    efi_entry := root_dir_offset;
    copy_string_to_buffer(*image[efi_entry], "EFI        ", 11);
    image[efi_entry + 11] = 0x10;  // Directory attribute
    first_cluster := 2;
    write_u16(*image[efi_entry + 26], cast(u16) first_cluster);
    
    // Write EFI directory in data area
    efi_dir_offset := data_offset + (first_cluster - 2) * SECTORS_PER_CLUSTER * BYTES_PER_SECTOR;
    
    // . entry
    copy_string_to_buffer(*image[efi_dir_offset], ".          ", 11);
    image[efi_dir_offset + 11] = 0x10;
    write_u16(*image[efi_dir_offset + 26], cast(u16) first_cluster);
    
    // .. entry
    copy_string_to_buffer(*image[efi_dir_offset + 32], "..         ", 11);
    image[efi_dir_offset + 32 + 11] = 0x10;
    write_u16(*image[efi_dir_offset + 32 + 26], 0);
    
    // BOOT subdirectory entry
    copy_string_to_buffer(*image[efi_dir_offset + 64], "BOOT       ", 11);
    image[efi_dir_offset + 64 + 11] = 0x10;
    boot_cluster := 3;
    write_u16(*image[efi_dir_offset + 64 + 26], cast(u16) boot_cluster);
    
    // Write BOOT directory
    boot_dir_offset := data_offset + (boot_cluster - 2) * SECTORS_PER_CLUSTER * BYTES_PER_SECTOR;
    
    // . entry
    copy_string_to_buffer(*image[boot_dir_offset], ".          ", 11);
    image[boot_dir_offset + 11] = 0x10;
    write_u16(*image[boot_dir_offset + 26], cast(u16) boot_cluster);
    
    // .. entry
    copy_string_to_buffer(*image[boot_dir_offset + 32], "..         ", 11);
    image[boot_dir_offset + 32 + 11] = 0x10;
    write_u16(*image[boot_dir_offset + 32 + 26], cast(u16) first_cluster);
    
    // BOOTX64.EFI file entry
    copy_string_to_buffer(*image[boot_dir_offset + 64], "BOOTX64 EFI", 11);
    image[boot_dir_offset + 64 + 11] = 0x20;  // Archive attribute
    file_cluster := 4;
    write_u16(*image[boot_dir_offset + 64 + 26], cast(u16) file_cluster);
    write_u32(*image[boot_dir_offset + 64 + 28], cast(u32) boot_efi_data.count);
    
    // Write boot.efi data
    file_offset := data_offset + (file_cluster - 2) * SECTORS_PER_CLUSTER * BYTES_PER_SECTOR;
    memcpy(*image[file_offset], boot_efi_data.data, boot_efi_data.count);
    
    // Update FAT to mark clusters as used
    // Cluster 2 (EFI dir) -> EOF
    write_fat12_entry(*image[fat_offset], 2, 0xFFF);
    // Cluster 3 (BOOT dir) -> EOF
    write_fat12_entry(*image[fat_offset], 3, 0xFFF);
    // Cluster 4+ (file data) -> chain
    clusters_needed := (boot_efi_data.count + BYTES_PER_SECTOR * SECTORS_PER_CLUSTER - 1) / 
                       (BYTES_PER_SECTOR * SECTORS_PER_CLUSTER);
    for i: 0..clusters_needed - 1 {
        cluster := 4 + i;
        next := ifx i == clusters_needed - 1 then 0xFFF else cast(u16) (cluster + 1);
        write_fat12_entry(*image[fat_offset], cast(u16) cluster, next);
    }
    
    // Copy FAT1 to FAT2
    fat2_offset := fat_offset + SECTORS_PER_FAT * BYTES_PER_SECTOR;
    memcpy(*image[fat2_offset], *image[fat_offset], SECTORS_PER_FAT * BYTES_PER_SECTOR);

    array_resize(*image, IMAGE_SIZE);
    write_entire_file("efi_c.img", image.data, image.count);
    
    return image;
}

write_fat12_entry :: (fat: *u8, cluster: u16, value: u16) {
    offset := (cluster * 3) / 2;
    if cluster & 1 {
        // Odd cluster - high 12 bits
        fat[offset] = (fat[offset] & 0x0F) | cast(u8)((value & 0x0F) << 4);
        fat[offset + 1] = cast(u8)(value >> 4);
    } else {
        // Even cluster - low 12 bits
        fat[offset] = cast(u8)(value & 0xFF);
        fat[offset + 1] = (fat[offset + 1] & 0xF0) | cast(u8)((value >> 8) & 0x0F);
    }
}

write_primary_volume_descriptor :: (iso: *[..] u8, total_sectors: int, 
                                     root_dir_sector: int, path_table_sector: int) {
    vd: [SECTOR_SIZE] u8;
    
    vd[0] = 1;  // Type: Primary Volume Descriptor
    copy_string_to_buffer(*vd[1], "CD001", 5);
    vd[6] = 1;  // Version
    
    // System Identifier
    copy_string_to_buffer(*vd[8], "WIN32", 32);
    
    // Volume Identifier
    copy_string_to_buffer(*vd[40], "UEFI_BOOT", 32);
    
    // Volume Space Size (both byte orders)
    write_u32_both(*vd[80], cast(u32) total_sectors);
    
    // Volume Set Size
    write_u16_both(*vd[120], 1);
    
    // Volume Sequence Number
    write_u16_both(*vd[124], 1);
    
    // Logical Block Size
    write_u16_both(*vd[128], SECTOR_SIZE);
    
    // Path Table Size (estimate)
    write_u32_both(*vd[132], 10);
    
    // Path Table Location
    write_u32(*vd[140], cast(u32) path_table_sector);  // L-path table
    write_u32_be(*vd[148], cast(u32) (path_table_sector + 1));  // M-path table
    
    // Root Directory Record (at offset 156, 34 bytes)
    vd[156] = 34;  // Length
    vd[157] = 0;   // Extended attribute length
    write_u32_both(*vd[158], cast(u32) root_dir_sector);  // Location
    write_u32_both(*vd[166], SECTOR_SIZE * 2);  // Data length
    vd[182] = 0x02;  // Directory flag
    vd[183] = 1;  // File unit size
    vd[185] = 1;  // Volume sequence number
    vd[188] = 1;  // File identifier length
    vd[189] = 0;  // Root directory identifier
    
    // Volume Set Identifier
    copy_string_to_buffer(*vd[190], "UEFI_BOOT", 128);
    
    // Publisher
    copy_string_to_buffer(*vd[318], "", 128);
    
    write_data(iso, vd.data, SECTOR_SIZE);
}

write_boot_record_volume_descriptor :: (iso: *[..] u8) {
    vd: [SECTOR_SIZE] u8;
    
    vd[0] = 0;  // Type: Boot Record
    copy_string_to_buffer(*vd[1], "CD001", 5);
    vd[6] = 1;  // Version
    copy_string_to_buffer(*vd[7], "EL TORITO SPECIFICATION", 32);
    write_u32(*vd[71], BOOT_CATALOG_SECTOR);  // Boot catalog location
    
    write_data(iso, vd.data, SECTOR_SIZE);
}

write_volume_descriptor_terminator :: (iso: *[..] u8) {
    vd: [SECTOR_SIZE] u8;
    
    vd[0] = 255;  // Type: Terminator
    copy_string_to_buffer(*vd[1], "CD001", 5);
    vd[6] = 1;  // Version
    
    write_data(iso, vd.data, SECTOR_SIZE);
}

write_boot_catalog :: (iso: *[..] u8, esp_sector: int, esp_sector_count: int) {
    catalog: [SECTOR_SIZE] u8;
    
    // Validation Entry
    catalog[0] = 1;  // Header ID
    catalog[1] = 0;  // Platform ID: x86
    write_u16(*catalog[28], 0xAA55);  // Validation checksum signature
    catalog[30] = 0x55;
    catalog[31] = 0xAA;
    
    // Initial/Default Entry (at offset 32)
    catalog[32] = 0x88;  // Bootable, no emulation
    catalog[33] = 0;     // Media type: no emulation
    write_u16(*catalog[34], 0);  // Load segment
    catalog[36] = 0;     // System type
    catalog[37] = 0;     // Unused
    write_u16(*catalog[38], cast(u16) esp_sector_count);  // Sector count
    write_u32(*catalog[40], cast(u32) esp_sector);  // Load RBA
    
    write_data(iso, catalog.data, SECTOR_SIZE);
}

write_root_directory :: (iso: *[..] u8, esp_sector: int, esp_size: int) {
    dir: [SECTOR_SIZE * 2] u8;
    
    // . entry
    offset := 0;
    dir[offset] = 34;  // Length
    dir[offset + 25] = 0x02;  // Directory flag
    dir[offset + 32] = 1;  // Name length
    dir[offset + 33] = 0;  // Name: root
    
    // .. entry
    offset = 34;
    dir[offset] = 34;  // Length
    dir[offset + 25] = 0x02;  // Directory flag
    dir[offset + 32] = 1;  // Name length
    dir[offset + 33] = 1;  // Parent
    
    // ESP image file entry
    offset = 68;
    dir[offset] = 44;  // Length
    write_u32_both(*dir[offset + 2], cast(u32) esp_sector);
    write_u32_both(*dir[offset + 10], cast(u32) esp_size);
    dir[offset + 25] = 0x00;  // File flag
    dir[offset + 32] = 12;  // Name length
    copy_string_to_buffer(*dir[offset + 33], "EFIBOOT.IMG", 12);
    
    write_data(iso, dir.data, SECTOR_SIZE * 2);
}

write_path_tables :: (iso: *[..] u8) {
    // L-Path table
    pt: [SECTOR_SIZE] u8;
    pt[0] = 1;  // Name length
    pt[1] = 0;  // Extended attribute length
    write_u32(*pt[2], 1);  // Directory location
    write_u16(*pt[6], 1);  // Parent directory number
    pt[8] = 0;  // Directory identifier
    
    write_data(iso, pt.data, SECTOR_SIZE);
    
    // M-Path table (big-endian)
    pt_be: [SECTOR_SIZE] u8;
    pt_be[0] = 1;
    pt_be[1] = 0;
    write_u32_be(*pt_be[2], 1);
    write_u16_be(*pt_be[6], 1);
    pt_be[8] = 0;
    
    write_data(iso, pt_be.data, SECTOR_SIZE);
}

// Helper functions
write_sector :: (iso: *[..] u8, data: *u8, size: int) {
    if data {
        for i: 0..size-1 {
            array_add(iso, data[i]);
        }
    } else {
        for 0..size-1 {
            array_add(iso, 0);
        }
    }
}

write_data :: (iso: *[..] u8, data: *u8, size: int) {
    for i: 0..size-1 {
        array_add(iso, data[i]);
    }
}

pad_to_sector :: (iso: *[..] u8) {
    remainder := iso.count % SECTOR_SIZE;
    if remainder != 0 {
        padding := SECTOR_SIZE - remainder;
        for 0..padding-1 {
            array_add(iso, 0);
        }
    }
}

copy_string_to_buffer :: (dest: *u8, src: string, max_len: int) {
    len := min(src.count, max_len);
    memcpy(dest, src.data, len);
    // Pad with spaces
    for i: len..max_len-1 {
        dest[i] = #char " ";
    }
}

write_u16 :: (dest: *u8, value: u16) {
    dest[0] = cast(u8)(value & 0xFF);
    dest[1] = cast(u8)(value >> 8);
}

write_u16_be :: (dest: *u8, value: u16) {
    dest[0] = cast(u8)(value >> 8);
    dest[1] = cast(u8)(value & 0xFF);
}

write_u16_both :: (dest: *u8, value: u16) {
    write_u16(dest, value);
    write_u16_be(dest + 2, value);
}

write_u32 :: (dest: *u8, value: u32) {
    dest[0] = cast(u8)(value & 0xFF);
    dest[1] = cast(u8)((value >> 8) & 0xFF);
    dest[2] = cast(u8)((value >> 16) & 0xFF);
    dest[3] = cast(u8)(value >> 24);
}

write_u32_be :: (dest: *u8, value: u32) {
    dest[0] = cast(u8)(value >> 24);
    dest[1] = cast(u8)((value >> 16) & 0xFF);
    dest[2] = cast(u8)((value >> 8) & 0xFF);
    dest[3] = cast(u8)(value & 0xFF);
}

write_u32_both :: (dest: *u8, value: u32) {
    write_u32(dest, value);
    write_u32_be(dest + 4, value);
}
