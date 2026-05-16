Point :: struct {
    x, y: s32;
}

operator + :: inline (p1: Point, p2: Point) -> Point {
    return .{ p1.x + p2.x, p1.y + p2.y };
}

operator + :: inline (p1: Point, s: Size) -> Point {
    return .{ p1.x + s.width, p1.y + s.height };
}

operator + :: inline (p1: Point, s: s32) -> Point {
    return .{ p1.x + s, p1.y + s };
}

operator - :: inline (p1: Point, p2: Point) -> Point {
    return .{ p1.x - p2.x, p1.y - p2.y };
}

operator - :: inline (p1: Point, p2: Size) -> Point {
    return .{ p1.x - p2.width, p1.y - p2.height };
}

operator - :: inline (p1: Point, s: s32) -> Point {
    return .{ p1.x - s, p1.y - s };
}

clamp :: (point: Point, min: Point, max: Point) -> Point {
    return .{ clamp(point.x, min.x, max.x), clamp(point.y, min.y, max.y) };
}

Size :: struct {
    width, height: s32;
}

to_point :: inline (size: Size) -> Point {
    return cast,FORCE(Point)(size);
}

operator + :: inline (s1: Size, s2: Size) -> Size {
    return .{ s1.width + s2.width, s1.height + s2.height };
}

operator + :: inline (s1: Size, s: s32) -> Size {
    return .{ s1.width + s, s1.height + s };
}

operator - :: inline (s1: Size, s2: Size) -> Size {
    return .{ s1.width - s2.width, s1.height - s2.height };
}

operator - :: inline (s1: Size, s: s32) -> Size {
    return .{ s1.width - s, s1.height - s };
}

operator * :: inline (s1: Size, scale: s32) -> Size {
    return .{ s1.width * scale, s1.height * scale };
}


Rect :: struct {
    using position: Point; // top-left
    using size: Size;
}

rect_contains :: (using rect: *Rect, point: Point) -> bool {
    return point.x > x && point.x < x + width && point.y > y && point.y < y + height;
}



Display_Adapter :: struct {
    swap: (self: *Display_Adapter);
    get_size: (self: *Display_Adapter) -> size: Size;
    get_back_buffer: (self: *Display_Adapter) -> []u8;
    set_cursor: (self: *Display_Adapter, cursor_data: []u8);
    move_cursor: (self: *Display_Adapter, point: Point);

    clear: (self: *Display_Adapter) = gpu_clear;
    draw_rectangle: (self: *Display_Adapter, point: Point, size: Size, color: u32) = gpu_draw_rectangle;
}

dadapter: *Display_Adapter;

gpu_clear :: (da: *Display_Adapter) {
    // screen_width, screen_height := da.get_size(da);
    fb := da.get_back_buffer(da);

    raw_fb := fb.data;
    memset(raw_fb, 0, fb.count);
    // o := 0;
    // while o < fb.count {
    //     defer o += 4;
    //     // (cast(*u32)(*ram[o])).* = 0xFF00FFFF | (cast(u32)(o * 255 / (stride * height)) << 8);
    //     (cast(*u32)(*raw_fb[o])).* = 0xFFFF0000;
    //     // (cast(*u32)(*ram[o])).* = 0xFF00FFFF;
    // }
}

gpu_draw_rectangle :: (da: *Display_Adapter, using point: Point, using size: Size, color: u32) {
    screen_size := da.get_size(da);
    fb_bytes := da.get_back_buffer(da);
    // fb: []u32 = .{ fb_bytes.count / 4, cast(*u32)fb.data };
    cursor := (cast(*u32)fb_bytes.data) + cast(s64)(y * screen_size.width + x);
    // cursor := (cast(*u32)fb_bytes.data);

    cy := 0;
    // end_y := y + height;
    // end_x := x + width;

    // (cursor + width * 2 - 1).* = color;

    // while cy < height {
    //     defer cy += 1;
        // cx := 0;
        // while cx < width {
        //     defer cx += 1;
        //     cursor[(cy + y) * width + (x + cx)] = color;
        // }
    // }

    while cy < height {
        defer cy += 1;
        cx := 0;
        while cx < width {
            defer cx += 1;
            cursor[cx] = color;
        }
        cursor += cast(s64)screen_size.width;
    }
}

#load "virtio.jai";
#load "qxl.jai";
