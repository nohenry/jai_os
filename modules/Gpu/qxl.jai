Qxl_Io :: enum u32 {
    NOTIFY_CMD;
    NOTIFY_CURSOR;
    UPDATE_AREA;
    UPDATE_IRQ;
    NOTIFY_OOM;
    RESET;
    SET_MODE;                  /* qxl-1 */
    LOG;
    /* appended for qxl-2 */
    MEMSLOT_ADD;
    MEMSLOT_DEL;
    DETACH_PRIMARY;
    ATTACH_PRIMARY;
    CREATE_PRIMARY;
    DESTROY_PRIMARY;
    DESTROY_SURFACE_WAIT;
    DESTROY_ALL_SURFACES;
    /* appended for qxl-3 */
    UPDATE_AREA_ASYNC;
    MEMSLOT_ADD_ASYNC;
    CREATE_PRIMARY_ASYNC;
    DESTROY_PRIMARY_ASYNC;
    DESTROY_SURFACE_ASYNC;
    DESTROY_ALL_SURFACES_ASYNC;
    FLUSH_SURFACES_ASYNC;
    FLUSH_RELEASE;
    /* appended for qxl-4 */
    MONITORS_CONFIG_ASYNC;
}

Qxl_Point :: struct {
    x: s32;
    y: s32;
}

Qxl_Point_16 :: struct {
    x: s16;
    y: s16;
}

Qxl_Rect :: struct {
    top: s32;
    left: s32;
    bottom: s32;
    right: s32;
}

Qxl_URect :: struct {
    top: u32;
    left: u32;
    bottom: u32;
    right: u32;
}

Qxl_Rom :: struct {
    magic: u32;
    id: u32;
    update_id: u32;
    compression_level: u32;
    log_level: u32;
    mode: u32;			  /* qxl-1 */
    modes_offset: u32;
    num_io_pages: u32;
    pages_offset: u32;		  /* qxl-1 */
    draw_area_offset: u32;	  /* qxl-1 */
    surface0_area_size: u32;	  /* qxl-1 name: draw_area_size */
    ram_header_offset: u32;
    mm_clock: u32;
    /* appended for qxl-2 */
    n_surfaces: u32;
    flags: u64;
    slots_start: u8;
    slots_end: u8;
    slot_gen_bits: u8;
    slot_id_bits: u8;
    slot_generation: u8;
    /* appended for qxl-4 */
    client_present: u8;
    client_capabilities: [58]u8;
    client_monitors_config_crc: u32;
    client_monitors_config: struct {
        count: u16;
        padding: u16;
        heads: [64]Qxl_URect;
    };
};

Qxl_Mode :: struct {
    id          : u32;
    x_res       : u32;
    y_res       : u32;
    bits        : u32;
    stride      : u32;
    x_mili      : u32;
    y_mili      : u32;
    orientation : u32;
};

Qxl_Cmd_Type :: enum u32 {
    NOP;
    DRAW;
    UPDATE;
    CURSOR;
    MESSAGE;
    SURFACE;
}

Qxl_Ring :: struct (T: Type, n: u32) {
    num_items: u32;
    prod: u32;
    notify_on_prod: u32;
    cons: u32;
    notify_on_cons: u32;
    items: [n]T #align 4;
} #no_padding

ring_is_full :: inline (ring: *Qxl_Ring) -> bool {
    return ring.prod - ring.cons == ring.num_items;
}

ring_prod_wait :: (ring: *Qxl_Ring) -> wait:bool {
    wait := ring_is_full(ring);
    if wait {
        ring.notify_on_cons = ring.cons + 1;
        #asm { mfence; };
        wait = ring_is_full(ring);
    }
    return wait;
}

ring_push :: inline (ring: *Qxl_Ring($T, $N), item: T) -> notify:bool {
    idx := ring.prod & (ring.num_items - 1);
    ring.items[idx] = item;
    ring.prod += 1;
    #asm { mfence; };
    return ring.prod == ring.notify_on_prod;
}

Qxl_Command :: struct {
    data: u64 #align 4;
    type: Qxl_Cmd_Type;
    padding: u32;
} #no_padding

Qxl_Release_Info :: union {
    id: u64 #align 4;      // in
    next: u64 #align 4;    // out
};

Qxl_Update_Cmd :: struct {
    release_info: Qxl_Release_Info;
    area: Qxl_Rect;
    update_id: u32;
    surface_id: u32;
};

Qxl_Command_Ring :: Qxl_Ring(Qxl_Command, 32);
Qxl_Cursor_Ring  :: Qxl_Ring(Qxl_Command, 32);
Qxl_Release_Ring :: Qxl_Ring(u64, 8);

Qxl_Memslot :: struct {
    mem_start: u64 #align 4;
    mem_end  : u64 #align 4;
} #no_padding

Qxl_Surface_Cmd_Type :: enum u8 {
    CREATE;
    DESTROY;
}

Qxl_Surface :: struct {
    format : u32 #align 1;
    width  : u32 #align 1;
    height : u32 #align 1;
    stride : s32 #align 1;
    data   : u64 #align 1;
}

Qxl_Surface_Cmd :: struct {
    release_info: Qxl_Release_Info #align 1;
    surface_id: u32 #align 1;
    type: Qxl_Surface_Cmd_Type #align 1;
    flags: u32 #align 1;
    surface_create: Qxl_Surface #align 1;
}

Qxl_Surface_Create :: struct {
    width: u32;
    height: u32;
    stride: s32;
    format: u32;
    position: u32;
    mouse_mode: u32;
    flags: u32;
    type: u32;
    mem: u64;
} #no_padding;

Qxl_Ram :: struct {
    magic: u32;
    int_pending: u32;
    int_mask: u32;
    log_buffer: [4096]u8;
    command_ring: Qxl_Command_Ring;
    cursor_ring: Qxl_Cursor_Ring;
    release_ring: Qxl_Release_Ring;
    update_area: Qxl_Rect;
    update_surface: u32;

    memslot: Qxl_Memslot;
    create_surface: Qxl_Surface_Create #align 4;
} #no_padding

Spice_Clip_Type :: enum u32 {
    NONE;
    RECTS;
}

Spice_Ropd :: enum_flags u16 {
    INVERS_SRC   :: 1 << 0;
    INVERS_BRUSH :: 1 << 1;
    INVERS_DEST  :: 1 << 2;
    OP_PUT       :: 1 << 3;
    OP_OR        :: 1 << 4;
    OP_AND       :: 1 << 5;
    OP_XOR       :: 1 << 6;
    OP_BLACKNESS :: 1 << 7;
    OP_WHITENESS :: 1 << 8;
    OP_INVERS    :: 1 << 9;
    INVERS_RES   :: 1 << 10;
    MASK         :: 0x7ff;
}

Qxl_Mask :: struct {
    flags: u8;
    pos: Qxl_Point #align 1;
    bitmap: u64 #align 1;
} #no_padding

Qxl_Brush :: struct {
    type: u32; 
    color: u32;
}

Qxl_Fill :: struct {
    brush: Qxl_Brush;
    rop_descriptor: Spice_Ropd;
    mask: Qxl_Mask;
}

Qxl_Clip :: struct {
    type: Spice_Clip_Type;
    data: u64 #align 1;
} #no_padding

Qxl_Clip_Rects :: struct {
    num_rects: u32 #align 1;
    chunk: Qxl_Data_Chunk #align 1;
} #no_padding


Qxl_Copy :: struct {
    src_bitmap: u64 #align 1;
    src_area: Qxl_Rect #align 1;
    rop_descriptor: Spice_Ropd #align 1;
    scale_mode: u8 #align 1;
    mask: Qxl_Mask #align 1;
} #no_padding

Qxl_Drawable_Type :: enum u8 {
    NOP;
    FILL;
    OPAQUE;
    COPY;
    BITS;
    BLEND;
    BLACKNESS;
    WHITENESS;
    INVERS;
    ROP3;
    STROKE;
    TEXT;
    TRANSPARENT;
    ALPHA_BLEND;
    COMPOSIT;
}

Qxl_Effect_Type :: enum u8 {
    BLEND            :: 0;
    OPAQUE           :: 1;
    REVERT_ON_DUP    :: 2;
    BLACKNESS_ON_DUP :: 3;
    WHITENESS_ON_DUP :: 4;
    NOP_ON_DUP       :: 5;
    NOP              :: 6;
}

Qxl_Drawable :: struct {
    release_info: Qxl_Release_Info #align 1;
    surface_id: u32 #align 1;
    effect: Qxl_Effect_Type #align 1;
    type: Qxl_Drawable_Type #align 1;
    self_bitmap: u8 #align 1;
    self_bitmap_area: Qxl_Rect #align 1;
    bbox: Qxl_Rect #align 1;
    clip: Qxl_Clip #align 1;
    mm_time: u32 #align 1;
    surfaces_dest: [3]s32 #align 1;
    surfaces_rects: [3]Qxl_Rect #align 1;
    union {
        fill: Qxl_Fill #align 1;
        // QXLOpaque opaque;
        copy: Qxl_Copy #align 1;
        // QXLTransparent transparent;
        // QXLAlphaBlend alpha_blend;
        // QXLCopyBits copy_bits;
        // QXLBlend blend;
        // QXLRop3 rop3;
        // QXLStroke stroke;
        // QXLText text;
        blackness: Qxl_Mask #align 1;
        // QXLInvers invers;
        // QXLWhiteness whiteness;
        // QXLComposite composite;
    };
} #no_padding

Spice_Image_Type :: enum u8 {
    BITMAP              :: 0;
    QUIC                :: 1;
    RESERVED            :: 2;
    LZ_PLT              :: 100;
    LZ_RGB              :: 101;
    GLZ_RGB             :: 102;
    FROM_CACHE          :: 103;
    SURFACE             :: 104;
    JPEG                :: 105;
    FROM_CACHE_LOSSLESS :: 106;
    ZLIB_GLZ_RGB        :: 107;
    JPEG_ALPHA          :: 108;
}

Spice_Bitmap_Fmt :: enum u8 {
    _INVALID;
    _1BIT_LE;
    _1BIT_BE;
    _4BIT_LE;
    _4BIT_BE;
    _8BIT;
    _16BIT;
    _24BIT;
    _32BIT;
    _RGBA;
    _8BIT_A;
}

Spice_Bitmap_Flags :: enum_flags u8 {
    PAL_CACHE_ME   :: 1 << 0;
    PAL_FROM_CACHE :: 1 << 1;
    TOP_DOWN       :: 1 << 2;
    MASK           :: 0x7;
}

Qxl_Data_Chunk :: struct {
    data_size: u32 #align 1;
    prev_chunk: u64 #align 1;
    next_chunk: u64 #align 1;
    // uint8_t data[0];
} #no_padding

Qxl_Bitmap :: struct {
    format: Spice_Bitmap_Fmt #align 1;
    flags: Spice_Bitmap_Flags #align 1;
    x: u32 #align 1;
    y: u32 #align 1;
    stride: u32 #align 1;
    palette: u64 #align 1;
    data: u64 #align 1;
} #no_padding

Qxl_Image_Descriptor :: struct {
    id: u64 #align 1;
    type: Spice_Image_Type #align 1;
    flags: u8 #align 1;
    width: u32 #align 1;
    height: u32 #align 1;
} #no_padding

Qxl_Image :: struct {
    descriptor: Qxl_Image_Descriptor #align 1;
    union { // variable length
        bitmap: Qxl_Bitmap #align 1;
        // QXLQUICData quic;
        surface_id: u32 #align 1;
    };
} #no_padding

Spice_Cursor_Type :: enum u16 {
    ALPHA;
    MONO;
    COLOR4;
    COLOR8;
    COLOR16;
    COLOR24;
    COLOR32;
}

Qxl_Cursor_Header :: struct {
    unique: u64 #align 1;
    type: Spice_Cursor_Type #align 1;
    width: u16 #align 1;
    height: u16 #align 1;
    hot_spot_x: u16 #align 1;
    hot_spot_y: u16 #align 1;
} #no_padding

Qxl_Cursor :: struct {
    header: Qxl_Cursor_Header #align 1;
    data_size: u32 #align 1;
    chunk: Qxl_Data_Chunk #align 1;
} #no_padding

Qxl_Cursor_Command_Type :: enum u8 {
    SET;
    MOVE;
    HIDE;
    TRAIL;
}

QXL_CURSUR_DEVICE_DATA_SIZE :: 128;

Qxl_Cursor_Cmd :: struct {
    release_info: Qxl_Release_Info #align 1;
    type: Qxl_Cursor_Command_Type #align 1;
    union {
        set: struct {
            position: Qxl_Point_16 #align 1;
            visible: u8 #align 1;
            shape: u64 #align 1;
        } #align 1;
        trail: struct {
            length: u16 #align 1;
            frequency: u16 #align 1;
        } #align 1;
        position: Qxl_Point_16 #align 1;
    };
    device_data: [QXL_CURSUR_DEVICE_DATA_SIZE]u8 #align 1; //todo: dynamic size from rom
}


Qxl_Display_Adapter :: struct {
    #as using display_adapter: Display_Adapter;
    display_adapter.swap = qxl_swap;
    display_adapter.get_size = qxl_get_size;
    display_adapter.get_back_buffer = qxl_get_back_buffer;
    display_adapter.set_cursor = qxl_set_cursor;
    display_adapter.move_cursor = qxl_move_cursor;

    display_adapter.clear = qxl_clear;
    display_adapter.draw_rectangle = qxl_draw_rectangle;

    width, height: u32;
    io_base: u16;

    qxl_rom: *Qxl_Rom;
    qxl_ram: *Qxl_Ram;

    ram: *u8;
    vram: *u8;
    vram_fb_offset: u64;
    vram_bb_offset: u64;
    vram_cursor_offset: u64;

    next_ram_offset: s64;
}

align_of :: inline ($T: Type) -> s64 {
    a: [2]T = ---;
    return *a[1] - *a[0];
}

qxl_reset_ram :: inline (qxl: *Qxl_Display_Adapter) {
    qxl.next_ram_offset = 0;
}
qxl_alloc_ram :: inline (qxl: *Qxl_Display_Adapter, $T: Type) -> *T, idx: u64 {
    result := align_forward(cast(s64)qxl.ram + cast(s64)qxl.next_ram_offset, #run align_of(T));
    qxl.next_ram_offset += result - cast(s64)qxl.ram + size_of(T);
    return cast(*T)result, slot_address(cast(u64)result - cast(u64)qxl.ram, 0);
}

qxl_alloc_ram :: inline (qxl: *Qxl_Display_Adapter, size: u64) -> *void, idx: u64 {
    result := qxl.ram + qxl.next_ram_offset;
    qxl.next_ram_offset += cast(s64)size;
    return cast(*void)result, slot_address(cast(u64)result - cast(u64)qxl.ram, 0);
}

qxl_clear :: (self_: *Display_Adapter) {
    using self := cast(*Qxl_Display_Adapter)self_;
    draw_cmd, draw_idx := qxl_alloc_ram(self, Qxl_Drawable);
    draw_cmd.* = .{
        release_info=.{
            next=cast(u64)ram,
        },
        surface_id=1,
        effect=.OPAQUE,
        type=.BLACKNESS,
        surfaces_dest=.[-1, -1, -1],
        bbox=.{ 0, 0, xx height, xx width },
        mm_time=40000,
        blackness=.{},
    };

    notify := ring_push(*qxl_ram.command_ring, .{
        type = .DRAW,
        data = draw_idx,
    });
    if notify out(io_base + cast(u16)Qxl_Io.NOTIFY_CMD, 1);
}

qxl_draw_rectangle :: (self_: *Display_Adapter, point: Point, size: Size, color: u32) {
    using self := cast(*Qxl_Display_Adapter)self_;
    draw_cmd, draw_idx := qxl_alloc_ram(self, Qxl_Drawable);

    // clip_rects_, clip_rects_idx := qxl_alloc_ram(self, size_of(Qxl_Clip_Rects) + size_of(Qxl_Rect));
    // clip_rects := cast(*Qxl_Clip_Rects)clip_rects_;
    // clip_rects.num_rects = 1;
    // clip_rects.chunk = .{
    //     next_chunk = 0,
    //     prev_chunk = 0,
    //     data_size = size_of(Qxl_Rect),
    // };
    // rect := cast(*Qxl_Rect)(clip_rects + 1);
    // rect.* = .{ point.y, point.x, xx size.height, xx size.width };

    draw_cmd.* = .{
        release_info=.{
            next=cast(u64)ram,
        },
        surface_id=1,
        effect=.OPAQUE,
        type=.FILL,
        surfaces_dest=.[-1, -1, -1],
        // bbox=.{ point.x, point.y, xx size.width, xx size.height },
        bbox=.{ point.y, point.x, point.y + xx size.height, point.x + xx size.width },
        // bbox=.{ 100, 0, xx height, xx width },
        // clip=.{ .RECTS, clip_rects_idx },
        mm_time=40000,
        fill=.{
            brush=.{
                type=1,
                color=color,
            },
            rop_descriptor=.OP_PUT,
        }
    };

    notify := ring_push(*qxl_ram.command_ring, .{
        type = .DRAW,
        data = draw_idx,
    });
    if notify out(io_base + cast(u16)Qxl_Io.NOTIFY_CMD, 1);
}

qxl_swap :: (self_: *Display_Adapter) {
    using self := cast(*Qxl_Display_Adapter)self_;

    draw_cmd, draw_idx := qxl_alloc_ram(self, Qxl_Drawable);
    image, img_idx := qxl_alloc_ram(self, Qxl_Image);

    chunk := cast(*Qxl_Data_Chunk)(vram + vram_bb_offset);
    chunk.next_chunk = 0;
    chunk.prev_chunk = 0;
    chunk.data_size = width * height * 4;

    // image.* = .{
    //     descriptor=.{
    //         id=0,
    //         type=.BITMAP,
    //         flags=0,
    //         width=width,
    //         height=height,
    //     },
    //     bitmap=.{
    //         format=._32BIT,
    //         flags=.TOP_DOWN,
    //         x=width, y=height,
    //         stride=width*4,
    //         palette=0,
    //         data=slot_address(cast(u64)chunk - cast(u64)vram, 1),
    //     },
    // };

    image.* = .{
        descriptor=.{
            id=0,
            type=.SURFACE,
            flags=0,
            width=width,
            height=height,
        },
        surface_id=1,
    };

    draw_cmd.* = .{
        release_info=.{
            next=cast(u64)ram,
        },
        surface_id=0,
        effect=.OPAQUE,
        type=.COPY,
        surfaces_dest=.[1, -1, -1],
        bbox=.{ 0, 0, xx height, xx width },
        mm_time=40000,
        // fill=.{
        //     brush=.{
        //         type=1,
        //         color=0xFFFFFFFF,
        //     },
        //     rop_descriptor=.OP_PUT,
        // }
        copy=.{
            src_area=.{ 0, 0, xx height, xx width },
            rop_descriptor=.OP_PUT,
            src_bitmap=img_idx,
        },
    };

    notify := ring_push(*qxl_ram.command_ring, .{
        type = .DRAW,
        data = draw_idx,
    });
    if notify out(io_base + cast(u16)Qxl_Io.NOTIFY_CMD, 1);

    qxl_ram.update_area = .{ 0, 0, xx height, xx width };
    qxl_ram.update_surface = 0;
    out(io_base + cast(u16)Qxl_Io.UPDATE_AREA, 1);
    out(io_base + cast(u16)Qxl_Io.FLUSH_SURFACES_ASYNC, 1);

    for 0..100 { #asm { pause; }; }
    qxl_reset_ram(self);
}


qxl_get_size :: (self_: *Display_Adapter) -> size: Size {
    self := cast(*Qxl_Display_Adapter)self_;
    return .{ cast(s32)self.width, cast(s32)self.height };
}

qxl_get_back_buffer :: (self_: *Display_Adapter) -> []u8 {
    self := cast(*Qxl_Display_Adapter)self_;
    return .{ 4 * cast(s64)self.width * cast(s64)self.height, self.vram + self.vram_bb_offset + size_of(Qxl_Data_Chunk) };
}

qxl_set_cursor :: (self_: *Display_Adapter, cursor_data: []u8) {
    using self := cast(*Qxl_Display_Adapter)self_;

    while true {
        wait := ring_prod_wait(*qxl_ram.cursor_ring);
        if !wait break;
    }

    memcpy(vram + vram_cursor_offset + size_of(Qxl_Cursor), cursor_data.data, cursor_data.count);
    // memcpy(vram + vram_bb_offset, cursor_data.data, 64 * 64 * 4);
    // memset(vram + vram_bb_offset, 0, 64 * 64 * 4 * 100);

    cursor_cmd := cast(*Qxl_Cursor_Cmd)ram;
    cursor_cmd.* = .{
        release_info=.{
            next=cast(u64)ram,
        },
        type=.SET,
        set=.{
            position=.{200, 200},
            visible=1,
            shape=slot_address(vram_cursor_offset, 1),
        },
    };

    notify := ring_push(*qxl_ram.cursor_ring, .{
        type = .CURSOR,
        data = slot_address(0, 0),
    });
    if notify out(io_base + cast(u16)Qxl_Io.NOTIFY_CURSOR, 1);
}

qxl_move_cursor :: (self_: *Display_Adapter, using point: Point) {
    if true return;
    using self := cast(*Qxl_Display_Adapter)self_;

    offset: u64 = size_of(Qxl_Drawable) + size_of(Qxl_Image);
    cursor_cmd := cast(*Qxl_Cursor_Cmd)(ram + offset);
    cursor_cmd.* = .{
        release_info=.{
            next=cast(u64)(ram + offset),
        },
        type=.MOVE,
        position=.{cast(s16)x, cast(s16)y},
    };

    notify := ring_push(*qxl_ram.cursor_ring, .{
        type = .CURSOR,
        data = slot_address(offset, 0),
    });
    if notify out(io_base + cast(u16)Qxl_Io.NOTIFY_CURSOR, 1);   
}

slot_address :: inline (address: u64, slot_id: u8, generation_id: u8 = 0) -> u64 {
    return (address & 0x0000FFFFFFFFFFFF) | ((cast(u64)slot_id) << (64 - 8)) | ((cast(u64)generation_id) << (64 - 8 - 8));
}

qxl_irq_handler :: () {
    using self := cast(*Qxl_Display_Adapter)dadapter;
    pending := atomic_swap(*qxl_ram.int_pending, 0);
    if pending & 4 {

    } else {
        print("qxl_irq: %\n", pending);
    }

    // qxl_ram.int_mask = 0xFF;
    out(io_base + cast(u16)Qxl_Io.UPDATE_IRQ, 0);
}

do_qxl_stuff :: (device: Pci_Device) {
    device.header_type_0.status |= 0b100;

    base := cast(*void)pci_get_bar(*device, 2);
    qxl_rom := cast(*Qxl_Rom)base;
    qxl_ram := cast(*Qxl_Ram)(pci_get_bar(*device, 0) + qxl_rom.ram_header_offset);

    assert(qxl_rom.magic == 0x4f525851);

    mode_count := cast(*u32)(base + qxl_rom.modes_offset);
    modes_data := cast(*Qxl_Mode)(cast(*u32)(base + qxl_rom.modes_offset) + 1);
    modes := []Qxl_Mode.{ cast(s64)mode_count.*, modes_data };
    mode_id: s32 = -1;
    for modes {
        if it.x_res == 1600 && it.y_res == 1200 && it.bits == 32 {
            mode_id = cast(s32)it_index;
        }

        // if it.x_res == 800 && it.y_res == 600 && it.bits == 32 && it.orientation == 0 {
        //     mode_id = cast(s32)it_index;
        // }
    }

    io_base := cast(u16)pci_get_bar(*device, 3);
    out(io_base + cast(u16)Qxl_Io.RESET, 0);

    // qxl_ram.int_pending = 0;
    // qxl_ram.int_mask = 0xFF;
    // out(io_base + cast(u16)Qxl_Io.UPDATE_IRQ, 0);

    vram := cast(*u8)pci_get_bar(*device, 1);
    vram_size := size(*device, 0);
    ram := cast(*u8)pci_get_bar(*device, 0);
    // ram_size := cast(u64)size(*device, 0);
    ram_size := qxl_rom.ram_header_offset;

    qxl_ram.memslot.mem_start = cast(u64)lookup_address(ram);
    qxl_ram.memslot.mem_end = qxl_ram.memslot.mem_start + ram_size;
    out(io_base + cast(u16)Qxl_Io.MEMSLOT_ADD, 0);

    qxl_ram.memslot.mem_start = cast(u64)lookup_address(vram);
    qxl_ram.memslot.mem_end = qxl_ram.memslot.mem_start + vram_size;
    out(io_base + cast(u16)Qxl_Io.MEMSLOT_ADD, 1);

    qxl_ram.create_surface.width = modes[mode_id].x_res;
    qxl_ram.create_surface.height = modes[mode_id].y_res;
    qxl_ram.create_surface.stride = cast(s32)modes[mode_id].stride;
    qxl_ram.create_surface.format = 32;
    qxl_ram.create_surface.mouse_mode = 1;
    qxl_ram.create_surface.mem = slot_address(0, 1);
    out(io_base + cast(u16)Qxl_Io.CREATE_PRIMARY, 0);


    width := modes[mode_id].x_res;
    height := modes[mode_id].y_res;
    stride := modes[mode_id].stride;


    display_adapter := New(Qxl_Display_Adapter);
    dadapter = display_adapter;
    display_adapter.width = width;
    display_adapter.height = height;
    display_adapter.io_base = io_base;
    display_adapter.qxl_rom = qxl_rom;
    display_adapter.qxl_ram = qxl_ram;
    display_adapter.ram = ram;
    display_adapter.vram = vram;

    display_adapter.vram_fb_offset = 0;
    display_adapter.vram_bb_offset = width * height * 4;
    display_adapter.vram_cursor_offset = display_adapter.vram_bb_offset + width * height * 4 + size_of(Qxl_Data_Chunk);

    create_surface, mem_idx := qxl_alloc_ram(display_adapter, Qxl_Surface_Cmd);
    create_surface.* = .{
        release_info=.{
            next=cast(u64)ram,
        },
        surface_id=1,
        type=.CREATE,
        flags=0,
        surface_create=.{
            format=32,
            width=modes[mode_id].x_res,
            height=modes[mode_id].y_res,
            stride=cast(s32)modes[mode_id].stride,
            data=slot_address(display_adapter.vram_bb_offset + size_of(Qxl_Data_Chunk), 1),
        },
    };

    notify := ring_push(*qxl_ram.command_ring, .{
        type = .SURFACE,
        data = mem_idx,
    });
    if notify out(io_base + cast(u16)Qxl_Io.NOTIFY_CMD, 1);

    cursor := cast(*Qxl_Cursor)(vram + display_adapter.vram_cursor_offset);
    cursor.* = .{
        header=.{
            unique=0,
            type=.ALPHA,
            width=64,
            height=64,
            hot_spot_x=0,
            hot_spot_y=0,
        },
        data_size=64 * 64 * 4,
        chunk=.{
            next_chunk=0,
            prev_chunk=0,
            data_size=64 * 64 * 4,
        }
    };
}


#scope_file
#import "Basic";
#import "Kernel";
#import "X86";
#import "Atomics";