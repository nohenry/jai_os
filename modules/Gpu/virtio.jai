
Virtio_Cfg_Type :: enum u8 {
    /* Common configuration */
    COMMON_CFG :: 1;
    /* Notifications */
    NOTIFY_CFG :: 2;
    /* ISR Status */
    ISR_CFG    :: 3;
    /* Device specific configuration */
    DEVICE_CFG :: 4;
    /* PCI configuration access */
    PCI_CFG    :: 5;
}

Virtio_Pci_Capability :: struct {
    cap_vndr : u8;    /* Generic PCI field: PCI_CAP_ID_VNDR */
    cap_next : u8;    /* Generic PCI field: next ptr. */
    cap_len  : u8;    /* Generic PCI field: capability length */
    cfg_type : Virtio_Cfg_Type;    /* Identifies the structure. */
    bar      : u8;    /* Where to find it. */
    padding  : [3]u8; /* Pad to full dword. */
    offset   : u32;   /* Offset within bar. */
    length   : u32;   /* Length of the structure, in bytes. */
}

Virtio_Notify_Capability :: struct {
    #as using header: Virtio_Pci_Capability;
    notify_off_multiplier: u32;
}

Virtio_Device_Status :: enum_flags u8 {
    ACKNOWLEDGE        :: 1;
    DRIVER             :: 2;
    DRIVER_OK          :: 4;
    FEATURES_OK        :: 8;
    DEVICE_NEEDS_RESET :: 64;
    FAILED             :: 128;
}

Virtio_Pci_Common_Cfg :: struct {
    /* About the whole device. */
    device_feature_select: u32;     /* read-write */
    device_feature: u32;            /* read-only for driver */
    driver_feature_select: u32;     /* read-write */
    driver_feature: u32;            /* read-write */
    msix_config: u16;               /* read-write */
    num_queues: u16;                /* read-only for driver */
    device_status: Virtio_Device_Status;               /* read-write */
    config_generation: u8;           /* read-only for driver */

    /* About a specific virtqueue. */
    queue_select: u16;              /* read-write */
    queue_size: u16;                /* read-write */
    queue_msix_vector: u16;         /* read-write */
    queue_enable: u16;              /* read-write */
    queue_notify_off: u16;          /* read-only for driver */
    queue_desc: u64;                /* read-write */
    queue_driver: u64;              /* read-write */
    queue_device: u64;              /* read-write */
}

Virtio_Device :: struct {
    common_cfg: *Virtio_Pci_Common_Cfg;
    notify_capability: *Virtio_Notify_Capability;
    isr: *u32;
    notify: *u16;
    bar_mapping: [6]u64;
}

Virtio_Descriptor_Flags :: enum_flags u16 {
    /* This marks a buffer as continuing via the next field. */
    NEXT     :: 1;
    /* This marks a buffer as device write-only (otherwise device read-only). */
    WRITE    :: 2;
    /* This means the buffer contains a list of buffer descriptors. */
    INDIRECT :: 4;
}

Virtio_Descriptor :: struct {
    address: u64;
    len: u32;
    flags: Virtio_Descriptor_Flags;
    next: u16;
}

Virtio_Available :: struct {
    flags: u16;
    idx: u16;
    first_ring: u16;
}

Virtio_Used_Element :: struct {
    id: u32;
    len: u32;
}

Virtio_Used :: struct {
    flags: u16;
    idx: u16;
    first_element: Virtio_Used_Element;
}

operator *[] :: inline (used: *Virtio_Available, index: u64) -> *u16 {
    return (*used.first_ring) + index;
}

operator *[] :: inline (used: *Virtio_Used, index: u64) -> *Virtio_Used_Element {
    return (*used.first_element) + index;
}

Virtio_Queue :: struct {
    descriptors: *Virtio_Descriptor;
    available  : *Virtio_Available;
    used       : *Virtio_Used;
    notify: *u16;
    queue_index: u16;
    queue_size: u16;

    last_used_index: u16 = 0;
    last_used_freed: u16 = 0;

    chain_start_idx, chain_end_idx: u16;
    free_head: u16 = 0;
}

init_queue :: (using queue: *Virtio_Queue) {
    i : u16 = 0;
    while i < queue_size {
        defer i += 1;
        descriptors[i].flags = .NEXT; // @Cleanup: not sure if this really needs to be set
        descriptors[i].next = cast,trunc(u16)(i + 1);
    }
    #import "Sloppy_Math";
    assert(queue_size < max_of_type(u16), "this free list uses an invalid index as a dummy node, we do not support the queue size taking up all of a u16 :(");
}

virtio_alloc :: (using queue: *Virtio_Queue) -> u16, success:bool {
    idx := queue.free_head;
    if idx >= queue.queue_size return 0, false;
    queue.free_head = queue.descriptors[idx].next;
    return idx, true;
}

descriptorss :: (queue: *Virtio_Queue, body: Code, flags: For_Flags) #expand {
    i : u64 = 0;
    while i < queue.queue_size {
        defer i += 1;
        `it_index := i;
        `it := queue.descriptors[i];
        #insert body;
    }
}

available :: (queue: *Virtio_Queue, body: Code, flags: For_Flags) #expand {
    i : u64 = 0;
    while i < queue.available.idx {
        defer i += 1;
        `it_index := i;
        `it := ((*queue.available.first_ring) + i).*;
        #insert body;
    }
}

useds :: (queue: *Virtio_Queue, body: Code, flags: For_Flags) #expand {
    i : u64 = 0;
    while i < queue.used.idx {
        defer i += 1;
        `it_index := i;
        `it := ((*queue.used.first_element) + i).*;
        #insert body;
    }
}

virtio_chain_begin :: (queue: *Virtio_Queue) {
    queue.chain_start_idx = queue.free_head;
    queue.chain_end_idx = queue.free_head;
}

virtio_chain_end :: (using queue: *Virtio_Queue) {
    if descriptors[chain_end_idx].flags & .NEXT {
        descriptors[chain_end_idx].flags &= ~.NEXT;
    }
    descriptors[chain_end_idx].next = 0;
    queue.available.*[queue.available.idx % queue.queue_size] = chain_start_idx;
    #asm { mfence; };
    available.idx += 1; // this is supposed to overflow
}

virtio_enqueue_chained :: (queue: *Virtio_Queue, buffer: *$T, writable := false) -> success:bool {
    idx, success := virtio_alloc(queue);
    if !success return false;
    queue.descriptors[idx].address = cast(u64)lookup_address(buffer);
    queue.descriptors[idx].len = size_of(T);
    queue.descriptors[idx].flags = ifx writable then .WRITE else .NEXT;
    queue.descriptors[idx].next = idx + 1;
    queue.chain_end_idx = idx;
    return true;
}

virtio_enqueue :: (queue: *Virtio_Queue, buffer: *$T) -> success:bool {
    idx, success := virtio_alloc(queue);
    if !success return false;
    queue.descriptors[idx].address = cast(u64)lookup_address(buffer);
    queue.descriptors[idx].len = size_of(T);
    queue.descriptors[idx].flags = 0;
    queue.descriptors[idx].next = 0;

    queue.available.*[queue.available.idx % queue.queue_size] = idx;
    #asm { mfence; };
    queue.available.idx += 1; // this is supposed to overflow
    return true;
}

virtio_enqueue_request :: (queue: *Virtio_Queue, request: *$Req, response: *$Res) -> success:bool {
    idx, success := virtio_alloc(queue);
    if !success return false;

    queue.descriptors[idx].address = cast(u64)lookup_address(request);
    queue.descriptors[idx].len = size_of(Req);
    queue.descriptors[idx].flags = .NEXT;

    idx_res, success1 := virtio_alloc(queue);
    if !success1 {
        queue.free_head = idx; // restore this
        return false;
    }
    queue.descriptors[idx].next = idx_res;
    queue.descriptors[idx_res].address = cast(u64)lookup_address(response);
    queue.descriptors[idx_res].len = size_of(Res);
    queue.descriptors[idx_res].flags = .WRITE;
    queue.descriptors[idx_res].next = 0;

    queue.available.*[queue.available.idx % queue.queue_size] = idx;
    #asm { mfence; };
    queue.available.idx += 1; // this is supposed to overflow

    return true;
}

virtio_free_used :: (using queue: *Virtio_Queue) {
    old_free_head := free_head;
    patch_next := *free_head;
    while last_used_freed != used.idx {
        defer last_used_freed += 1;
        idx := last_used_freed % queue_size;

        current := used.*[idx].id;
        while (descriptors[current].flags & .NEXT) != 0 {
            current = descriptors[current].next;
        }
        // current is last element
        descriptors[current].flags = .NEXT;
        // descriptors[current].next = free_head;
        patch_next.* = cast(u16)used.*[idx].id; // @Robustness: why is this id a u32?
        patch_next = *descriptors[current].next;
    }
    patch_next.* = old_free_head;
}

virtio_notify :: inline (queue: *Virtio_Queue) {
    atomic_swap(queue.notify, queue.queue_index);
}

virtio_poll :: inline (queue: *Virtio_Queue) {
    while queue.used.idx == queue.last_used_index {
        #asm { pause; };
    }

    queue.last_used_index = queue.used.idx;

    virtio_free_used(queue);
}

// virtio_enqueue :: (queue: *Virtio_Queue, chained_buffers: ..Any) {
//     for chained_buffers {
//         assert(it.type.type == .POINTER);
//         ptr_type := cast(*Type_Info_Pointer)it.type;
//         assert(ptr_type.pointer_to.type == .STRUCT);
//         struct_type := cast(*Type_Info_Struct)ptr_type.pointer_to;

//         queue.descriptors[idx].address = (cast(**void)it.value_pointer).*;
//         queue.descriptors[idx].len = struct_type.runtime_size;
//         if it_index < chained_buffers.count - 1 {
//             queue.descriptors[idx].flags = .NEXT;
//             queue.descriptors[idx].next = ;
//         } else {
//         }
//     }
// }

Virtio_Gpu_Config :: struct {
    events_read: u32;
    events_clear: u32;
    num_scanouts: u32;
    reserved: u32;
}

Virtio_Gpu_Device :: struct {
    #as using device: Virtio_Device;
    config: *Virtio_Gpu_Config;
    control_queue: Virtio_Queue;
    cursor_queue: Virtio_Queue;
}

Virtio_Gpu_Command :: enum u32 {
    /* 2d commands */
    VIRTIO_GPU_CMD_GET_DISPLAY_INFO        :: 0x0100;
    VIRTIO_GPU_CMD_RESOURCE_CREATE_2D      :: 0x0101;
    VIRTIO_GPU_CMD_RESOURCE_UNREF          :: 0x0102;
    VIRTIO_GPU_CMD_SET_SCANOUT             :: 0x0103;
    VIRTIO_GPU_CMD_RESOURCE_FLUSH          :: 0x0104;
    VIRTIO_GPU_CMD_TRANSFER_TO_HOST_2D     :: 0x0105;
    VIRTIO_GPU_CMD_RESOURCE_ATTACH_BACKING :: 0x0106;
    VIRTIO_GPU_CMD_RESOURCE_DETACH_BACKING :: 0x0107;
    VIRTIO_GPU_CMD_GET_CAPSET_INF          :: 0x0108;
    VIRTIO_GPU_CMD_GET_CAPSET              :: 0x0109;
    VIRTIO_GPU_CMD_GET_EDID                :: 0x010a;

    /* cursor commands */
    VIRTIO_GPU_CMD_UPDATE_CURSOR :: 0x0300;
    VIRTIO_GPU_CMD_MOVE_CURSOR   :: 0x0301;

    /* success responses */
    VIRTIO_GPU_RESP_OK_NODATA       :: 0x1100;
    VIRTIO_GPU_RESP_OK_DISPLAY_INFO :: 0x1101;
    VIRTIO_GPU_RESP_OK_CAPSET_INFO  :: 0x1102;
    VIRTIO_GPU_RESP_OK_CAPSET       :: 0x1103;
    VIRTIO_GPU_RESP_OK_EDID         :: 0x1104;

    /* error responses */
    VIRTIO_GPU_RESP_ERR_UNSPEC              :: 0x1200;
    VIRTIO_GPU_RESP_ERR_OUT_OF_MEMORY       :: 0x1201;
    VIRTIO_GPU_RESP_ERR_INVALID_SCANOUT_ID  :: 0x1202;
    VIRTIO_GPU_RESP_ERR_INVALID_RESOURCE_ID :: 0x1203;
    VIRTIO_GPU_RESP_ERR_INVALID_CONTEXT_ID  :: 0x1204;
    VIRTIO_GPU_RESP_ERR_INVALID_PARAMETER   :: 0x1205;
}

Virito_Gpu_Control_Header :: struct {
    command: Virtio_Gpu_Command;
    flags: u32;
    fence_id: u64;
    ctx_id: u32;
    padding_: u32;
}

Virtio_Gpu_Rect :: struct {
    x: u32;
    y: u32;
    width: u32;
    height: u32;
}

Virtio_Gpu_Resp_Display_Info :: struct  {
    #as using header: Virito_Gpu_Control_Header;
    modes: [16]struct {
        rect: Virtio_Gpu_Rect;
        enables: u32;
        flags: u32;
    };
}

Virtio_Gpu_Formats :: enum u32 {
    B8G8R8A8_UNORM :: 1;
    B8G8R8X8_UNORM :: 2;
    A8R8G8B8_UNORM :: 3;
    X8R8G8B8_UNORM :: 4;

    R8G8B8A8_UNORM :: 67;
    X8B8G8R8_UNORM :: 68;

    A8B8G8R8_UNORM :: 121;
    R8G8B8X8_UNORM :: 134;
}

Virtio_Gpu_Resource_Create_2d :: struct {
    #as using header: Virito_Gpu_Control_Header;
    header.command = .VIRTIO_GPU_CMD_RESOURCE_CREATE_2D;
    resource_id: u32;
    format: Virtio_Gpu_Formats;
    width: u32;
    height: u32;
}

Virtio_Gpu_Set_Scanout :: struct {
    #as using header: Virito_Gpu_Control_Header;
    header.command = .VIRTIO_GPU_CMD_SET_SCANOUT;
    rect: Virtio_Gpu_Rect;
    scanout_id: u32;
    resource_id: u32;
}

Virtio_Gpu_Resource_Flush :: struct {
    #as using header: Virito_Gpu_Control_Header;
    header.command = .VIRTIO_GPU_CMD_RESOURCE_FLUSH;
    rect: Virtio_Gpu_Rect;
    resource_id: u32;
    padding: u32;
}

Virtio_Gpu_Transfer_To_Host_2d :: struct {
    #as using header: Virito_Gpu_Control_Header;
    header.command = .VIRTIO_GPU_CMD_TRANSFER_TO_HOST_2D;
    rect: Virtio_Gpu_Rect;
    offset: u64;
    resource_id: u32;
    padding: u32;
}

Virtio_Gpu_Resource_Attach_Backing :: struct {
    #as using header: Virito_Gpu_Control_Header;
    header.command = .VIRTIO_GPU_CMD_RESOURCE_ATTACH_BACKING;
    resource_id: u32;
    nr_entries: u32;
}

Virtio_Gpu_Resource_Detach_Backing :: struct {
    #as using header: Virito_Gpu_Control_Header;
    header.command = .VIRTIO_GPU_CMD_RESOURCE_DETACH_BACKING;
    resource_id: u32;
    padding: u32;
}

Virtio_Gpu_Mem_Entry :: struct {
    addr: u64;
    length: u32;
    padding: u32;
}

Virtio_Gpu_Cursor_Pos :: struct {
    scanout_id: u32;
    x: u32;
    y: u32;
    padding: u32;
}

Virtio_Gpu_Update_Cursor :: struct {
    #as using header: Virito_Gpu_Control_Header;
    header.command = .VIRTIO_GPU_CMD_UPDATE_CURSOR;
    pos: Virtio_Gpu_Cursor_Pos;
    resource_id: u32;
    hot_x: u32;
    hot_y: u32;
    padding: u32;
}

Virtio_Gpu_Move_Cursor :: struct {
    #as using header: Virito_Gpu_Control_Header;
    header.command = .VIRTIO_GPU_CMD_MOVE_CURSOR;
    pos: Virtio_Gpu_Cursor_Pos;
    resource_id: u32;
    hot_x: u32;
    hot_y: u32;
    padding: u32;
}

virtio_get_bar :: inline (pci_device: *Pci_Device, device: *Virtio_Device, bar_index: u8) -> u64 {
    if device.bar_mapping[bar_index] return device.bar_mapping[bar_index];
    bar_address := address(pci_device, bar_index);
    bar_size := size(pci_device, bar_index);
    device.bar_mapping[bar_index] = cast(u64)virtual_heap_allocate_pages(cast(*void)bar_address, cast(s64)bar_size);
    return device.bar_mapping[bar_index];
}

virtio_submit_resource :: (queue: *Virtio_Queue, resource_id: u32, rect: Virtio_Gpu_Rect, offset: u64 = 0) #expand {
    transfer := Virtio_Gpu_Transfer_To_Host_2d.{
        rect=rect,
        offset=offset,
        resource_id=resource_id
    };
    resp_transfer := Virito_Gpu_Control_Header.{};

    flush := Virtio_Gpu_Resource_Flush.{
        rect=rect,
        resource_id=resource_id
    };
    resp_flush := Virito_Gpu_Control_Header.{};
    virtio_enqueue_request(queue, *transfer, *resp_transfer);
    virtio_enqueue_request(queue, *flush, *resp_flush);
}

Virtio_Display_Adapter :: struct {
    #as using display_adapter: Display_Adapter;
    display_adapter.swap = virtio_swap;
    display_adapter.get_size = virtio_get_size;
    display_adapter.get_back_buffer = virtio_get_back_buffer;
    display_adapter.set_cursor = virtio_set_cursor;
    display_adapter.move_cursor = virtio_move_cursor;

    gpu_device: Virtio_Gpu_Device;
    screen_rect: Virtio_Gpu_Rect;
    buffer_a_resource_id, buffer_b_resource_id: u32;
    buffer_a, buffer_b: []u8;
    front_buffer_is_b: bool;
}

virtio_swap :: (self_: *Display_Adapter) {
    self := cast(*Virtio_Display_Adapter)self_;
    resource_id := ifx self.front_buffer_is_b then self.buffer_a_resource_id else self.buffer_b_resource_id;
    virtio_submit_resource(*self.gpu_device.control_queue, resource_id, self.screen_rect);

    set_scanout := Virtio_Gpu_Set_Scanout.{
        rect=self.screen_rect,
        scanout_id=0,
        resource_id=resource_id,
    };
    resp_set_scanout := Virito_Gpu_Control_Header.{};
    virtio_enqueue_request(*self.gpu_device.control_queue, *set_scanout, *resp_set_scanout);
    virtio_notify(*self.gpu_device.control_queue);
    virtio_poll(*self.gpu_device.control_queue);
}


virtio_get_size :: (self_: *Display_Adapter) -> size: Size {
    self := cast(*Virtio_Display_Adapter)self_;
    return .{ cast(s32)self.screen_rect.width, cast(s32)self.screen_rect.height };
}

virtio_get_back_buffer :: (self_: *Display_Adapter) -> []u8 {
    self := cast(*Virtio_Display_Adapter)self_;
    if self.front_buffer_is_b {
        return self.buffer_a;
    } else {
        return self.buffer_b;
    }
}

virtio_set_cursor :: (self_: *Display_Adapter, cursor_data: []u8) {
    self := cast(*Virtio_Display_Adapter)self_;

    detach_backing := Virtio_Gpu_Resource_Detach_Backing.{
        resource_id=3,
    };
    resp_detach_backing := Virito_Gpu_Control_Header.{};

    attach_backing := Virtio_Gpu_Resource_Attach_Backing.{
        resource_id=3,
        nr_entries=1,
    };

    backing_entry := Virtio_Gpu_Mem_Entry.{ cast(u64)lookup_address(cursor_data.data), 64 * 64 * 4, 0 };
    resp_attach_backing := Virito_Gpu_Control_Header.{};

    virtio_enqueue_request(*self.gpu_device.control_queue, *detach_backing, *resp_detach_backing);
    virtio_notify(*self.gpu_device.control_queue);
    virtio_poll(*self.gpu_device.control_queue);

    virtio_chain_begin(*self.gpu_device.control_queue);
        virtio_enqueue_chained(*self.gpu_device.control_queue, *attach_backing);
        virtio_enqueue_chained(*self.gpu_device.control_queue, *backing_entry);
        virtio_enqueue_chained(*self.gpu_device.control_queue, *resp_attach_backing, writable=true);
    virtio_chain_end(*self.gpu_device.control_queue);
    virtio_submit_resource(*self.gpu_device.control_queue, 3, .{width=64, height=64});
    virtio_notify(*self.gpu_device.control_queue);

    update_cursor := Virtio_Gpu_Update_Cursor.{
        pos=.{scanout_id=0, x=200, y=200},
        resource_id=3,
        hot_x=0,
        hot_y=0,
    };
    res := Virito_Gpu_Control_Header.{};
    virtio_enqueue_request(*self.gpu_device.cursor_queue, *update_cursor, *res);
    virtio_notify(*self.gpu_device.cursor_queue);

    virtio_poll(*self.gpu_device.control_queue);
    virtio_poll(*self.gpu_device.cursor_queue);
}

virtio_move_cursor :: (self_: *Display_Adapter, point: Point) {
    self := cast(*Virtio_Display_Adapter)self_;

    // move_cursor := Virtio_Gpu_Move_Cursor.{
    //     pos=.{scanout_id=0, x=x, y=y},
    //     resource_id=3,
    // };
    // res := Virito_Gpu_Control_Header.{};
    // virtio_enqueue_request(*self.gpu_device.cursor_queue, *move_cursor, *res);
    // virtio_notify(*self.gpu_device.cursor_queue);
    // virtio_poll(*self.gpu_device.cursor_queue);
}

virtio_isr_handler :: () {
    print("viritoi sir\n");
}

virtio_device_init :: (device: *Virtio_Device) {
    device.common_cfg.device_status = 0;
    device.common_cfg.device_status |= .ACKNOWLEDGE;
    device.common_cfg.device_status |= .DRIVER;

    device.common_cfg.device_feature_select = 0;
    dev_feature_lo := device.common_cfg.device_feature;
    device.common_cfg.device_feature_select = 1;
    dev_feature_hi := device.common_cfg.device_feature;

    device_features := ((cast(u64)dev_feature_hi) << 32) | dev_feature_lo;

    driver_features := 1 << 32;
    device.common_cfg.driver_feature_select = 0;
    device.common_cfg.driver_feature = cast(u32)(driver_features & 0xFFFFFFFF);
    device.common_cfg.driver_feature_select = 1;
    device.common_cfg.driver_feature = cast(u32)(driver_features >> 32);

    device.common_cfg.device_status |= .FEATURES_OK;
    status := device.common_cfg.device_status;
}

virtio_create_queue :: (device: *Virtio_Device, pci_device: *Pci_Device, queue_index: u16) -> queue: Virtio_Queue {
    device.common_cfg.queue_select = queue_index;
    queue0_size := device.common_cfg.queue_size;
    queue0: Virtio_Queue;
    // queue0.descriptors = xx identity_allocate_pages((queue0_size * size_of(Virtio_Descriptor) + 4096 - 1) / 4096, writable=true, zero=true);
    // queue0.available   = xx identity_allocate_pages((size_of(Virtio_Available) - size_of(u16) + size_of(u16) * queue0_size + 4096 - 1) / 4096, writable=true, zero=true);
    // queue0.used        = xx identity_allocate_pages((size_of(Virtio_Used) - size_of(Virtio_Used_Element) + size_of(Virtio_Used_Element) * queue0_size + 4096 - 1) / 4096, writable=true, zero=true);
    queue0.descriptors = heap_allocate_pages(queue0_size * size_of(Virtio_Descriptor), zero=true);
    queue0.available   = heap_allocate_pages(size_of(Virtio_Available) - size_of(u16) + size_of(u16) * queue0_size, zero=true);
    queue0.used        = heap_allocate_pages(size_of(Virtio_Used) - size_of(Virtio_Used_Element) + size_of(Virtio_Used_Element) * queue0_size, zero=true);
    queue0.queue_size = queue0_size;
    queue0.queue_index = 0;
    init_queue(*queue0);

    device.common_cfg.queue_desc   = cast(u64)lookup_address(queue0.descriptors);
    device.common_cfg.queue_driver = cast(u64)lookup_address(queue0.available);
    device.common_cfg.queue_device = cast(u64)lookup_address(queue0.used);
    device.common_cfg.queue_enable = 1;

    bar := virtio_get_bar(pci_device, device, device.notify_capability.bar);
    queue0.notify = cast(*u16)(bar + device.notify_capability.offset + device.notify_capability.notify_off_multiplier * device.common_cfg.queue_notify_off);
    return queue0;
}

do_virtio_stuff :: (pci_device: Pci_Device) -> *Virtio_Display_Adapter {
    print("Doing Virtio Gpu %\n", pci_device.header_type_0);

    device: Virtio_Gpu_Device;
    pci_enumerate_capabilities(*pci_device, #code {
        cap := cast(*Virtio_Pci_Capability)it;
        if cap.cap_vndr != 9 continue;
        if cap.cfg_type == {
            case .COMMON_CFG;
                bar := virtio_get_bar(*pci_device, *device, cap.bar);
                device.common_cfg = cast(*Virtio_Pci_Common_Cfg)(bar + cap.offset);
            case .NOTIFY_CFG;
                bar := virtio_get_bar(*pci_device, *device, cap.bar);
                device.notify_capability = cast(*Virtio_Notify_Capability)cap;
            case .DEVICE_CFG;
                bar := virtio_get_bar(*pci_device, *device, cap.bar);
                device.config = cast(*Virtio_Gpu_Config)(bar + cap.offset);
            case .ISR_CFG;
                bar := virtio_get_bar(*pci_device, *device, cap.bar);
                device.isr = cast(*u32)(bar + cap.offset);
        }
    });

    register_irq_handler(pci_device.header_type_0.interrupt_line, virtio_isr_handler);
    virtio_device_init(*device);

    device.control_queue = virtio_create_queue(*device, *pci_device, 0);
    device.cursor_queue = virtio_create_queue(*device, *pci_device, 1);

    device.common_cfg.queue_select = 0;
    device.common_cfg.device_status |= .DRIVER_OK;









    cmd := Virito_Gpu_Control_Header.{
        command=.VIRTIO_GPU_CMD_GET_DISPLAY_INFO,
    };
    resp := Virtio_Gpu_Resp_Display_Info.{};

    print("here\n");
    virtio_enqueue_request(*device.control_queue, *cmd, *resp);
    virtio_notify(*device.control_queue);
    virtio_poll(*device.control_queue);

    virtio_create_resource :: (queue: *Virtio_Queue, resource_id: u32, format: Virtio_Gpu_Formats, rect: Virtio_Gpu_Rect, scanout_id: s64 = -1) -> fb:[]u8 #expand {
        create_2d := Virtio_Gpu_Resource_Create_2d.{
            resource_id=resource_id,
            format=format,
            width=rect.width,
            height=rect.height,
        };
        resp_create_2d := Virito_Gpu_Control_Header.{};

        attach_backing := Virtio_Gpu_Resource_Attach_Backing.{
            resource_id=resource_id,
            nr_entries=1,
        };
        fb_size := rect.width * rect.height * 4;
        fb_backing := heap_allocate_pages(fb_size);
        print("fb backing: %\n", cast(*void)fb_backing);
        backing_entry := Virtio_Gpu_Mem_Entry.{ cast(u64)lookup_address(fb_backing), fb_size, 0 };
        resp_attach_backing := Virito_Gpu_Control_Header.{};

        virtio_enqueue_request(queue, *create_2d, *resp_create_2d);
        virtio_chain_begin(queue);
            virtio_enqueue_chained(queue, *attach_backing);
            virtio_enqueue_chained(queue, *backing_entry);
            virtio_enqueue_chained(queue, *resp_attach_backing, writable=true);
        virtio_chain_end(queue);


        if scanout_id != -1 {
            set_scanout := Virtio_Gpu_Set_Scanout.{
                rect=rect,
                scanout_id=cast(u32)scanout_id,
                resource_id=resource_id,
            };
            resp_set_scanout := Virito_Gpu_Control_Header.{};
            virtio_enqueue_request(queue, *set_scanout, *resp_set_scanout);
        }

        return .{ cast(s64)fb_size, cast(*u8)fb_backing };
    }

    screen_size := Virtio_Gpu_Rect.{width=1680,height=1050};

    mode : u32 = 0;
    print("mode: %\n", resp.modes[mode].rect);
    buffer_a := virtio_create_resource(*device.control_queue, 1, .X8B8G8R8_UNORM, screen_size, mode);
    buffer_b := virtio_create_resource(*device.control_queue, 2, .X8B8G8R8_UNORM, screen_size);
    cursor := virtio_create_resource(*device.control_queue, 3, .A8B8G8R8_UNORM, .{width = 64, height = 64});
    // panel := virtio_create_resource(*device.control_queue, 3, .A8B8G8R8_UNORM, .{width = 100, height = 100}, mode);

    virtio_notify(*device.control_queue);
    virtio_poll(*device.control_queue);


    {
        raw_fb := buffer_a.data;
        memset(raw_fb, 0, buffer_a.count);
        o := 0;
        while o < buffer_a.count {
            defer o += 4;
            // (cast(*u32)(*ram[o])).* = 0xFF00FFFF | (cast(u32)(o * 255 / (stride * height)) << 8);
            (cast(*u32)(*raw_fb[o])).* = 0xFF0000FF;
            // (cast(*u32)(*ram[o])).* = 0xFF00FFFF;
        }
    }

    // {
    //     raw_fb := panel.data;
    //     memset(raw_fb, 0, fb.count);
    //     o := 0;
    //     while o < fb.count {
    //         defer o += 4;
    //         // (cast(*u32)(*ram[o])).* = 0xFF00FFFF | (cast(u32)(o * 255 / (stride * height)) << 8);
    //         (cast(*u32)(*raw_fb[o])).* = 0xFF00FFFF;
    //         // (cast(*u32)(*ram[o])).* = 0xFF00FFFF;
    //     }
    // }

    {
        raw_cursor := cursor.data;
        memset(raw_cursor, 0, cursor.count);
        // y := 0;
        // while y < 64 {
        //     defer y += 1;

        // }

        o := 0;
        while o < cursor.count {
            defer o += 4;
            // (cast(*u32)(*ram[o])).* = 0xFF00FFFF | (cast(u32)(o * 255 / (stride * height)) << 8);
            // (cast(*u32)(*raw_fb[o])).* = 0xFF00FFFF;
            (cast(*u32)(*raw_cursor[o])).* = 0x00000000;
        }
    }

    // virtio_submit_resource(*device.control_queue, 1, resp.modes[mode].rect);
    virtio_submit_resource(*device.control_queue, 3, .{width=64, height=64});
    // virtio_submit_resource(*device.control_queue, 3, .{x=100, y=100,width=100, height=100});
    virtio_notify(*device.control_queue);
    virtio_poll(*device.control_queue);

    {
        update_cursor := Virtio_Gpu_Update_Cursor.{
            pos=.{scanout_id=0, x=200, y=200},
            resource_id=3,
            hot_x=0,
            hot_y=0,
        };
        res := Virito_Gpu_Control_Header.{};
        virtio_enqueue_request(*device.cursor_queue, *update_cursor, *res);
        virtio_notify(*device.cursor_queue);
        virtio_poll(*device.cursor_queue);
    }
    // {
    //     move_cursor := Virtio_Gpu_Move_Cursor.{
    //         pos=.{scanout_id=0, x=300, y=300},
    //         resource_id=2,
    //     };
    //     res := Virito_Gpu_Control_Header.{};
    //     virtio_enqueue_request(*device.cursor_queue, *move_cursor, *res);
    //     virtio_notify(*device.cursor_queue);
    //     virtio_poll(*device.cursor_queue);
    // }

    adapter := New(Virtio_Display_Adapter);
    adapter.* = .{
        gpu_device=device,
        screen_rect=screen_size,
        buffer_a_resource_id=1,
        buffer_b_resource_id=2,
        buffer_a=buffer_a,
        buffer_b=buffer_b,
        front_buffer_is_b=false,
    };
    dadapter = adapter;
    return adapter;

    // while true {
    //     if device.config.events_read {
    //         print("EVENTS\n");
    //         virtio_enqueue_request(*device.control_queue, *cmd, *resp);
    //         virtio_notify(*device.control_queue);
    //         virtio_poll(*device.control_queue);
    //         print("new resp: %\n", resp);
    //         device.config.events_clear = 1;
    //     }
    //     #asm { pause; };
    // }
}

Virtio_Input_Config_Select :: enum u8 {
    UNSET     :: 0x00;
    ID_NAME   :: 0x01;
    ID_SERIAL :: 0x02;
    ID_DEVIDS :: 0x03;
    PROP_BITS :: 0x10;
    EV_BITS   :: 0x11;
    ABS_INFO  :: 0x12;
}

Virtio_Input_Absinfo :: struct {
    min: u32;
    max: u32;
    fuzz: u32;
    flat: u32;
    res: u32;
};

Virtio_Input_Devids :: struct {
    bustype: u16;
    vendor: u16;
    product: u16;
    version: u16;
}

Virtio_Input_Config :: struct {
    select: Virtio_Input_Config_Select;
    subsel: u8;
    size: u8;
    reserved: [5]u8;
    u: union {
        str: [128]u8;
        bitmap: [128]u8;
        abs: Virtio_Input_Absinfo;
        ids: Virtio_Input_Devids;
    };
}

Virtio_Input_Event :: struct { 
    type: u16; 
    code: u16; 
    value: s32;
}

Virtio_Input_Event_Type :: enum u8 {
    SYN      :: 0x00;
    KEY      :: 0x01;
    REL      :: 0x02;
    ABS      :: 0x03;
    MSC      :: 0x04;
    SW       :: 0x05;
    LED      :: 0x11;
    SND      :: 0x12;
    REP      :: 0x14;
    FF       :: 0x15;
    PWR      :: 0x16;
    FF_STATU :: 0x17;
    MAX      :: 0x1f;
}

Virtio_Input_Absolute :: enum u8 {
    X :: 0x00;
    Y :: 0x01;
    Z :: 0x02;
    RX :: 0x03;
    RY :: 0x04;
    RZ :: 0x05;
    THROTTLE :: 0x06;
    RUDDER :: 0x07;
    WHEEL :: 0x08;
    GAS :: 0x09;
    BRAKE :: 0x0a;
    HAT0X :: 0x10;
    HAT0Y :: 0x11;
    HAT1X :: 0x12;
    HAT1Y :: 0x13;
    HAT2X :: 0x14;
    HAT2Y :: 0x15;
    HAT3X :: 0x16;
    HAT3Y :: 0x17;
    PRESSURE :: 0x18;
    DISTANCE :: 0x19;
    TILT_X :: 0x1a;
    TILT_Y :: 0x1b;
    TOOL_WIDTH :: 0x1c;

    VOLUME :: 0x20;
    PROFILE :: 0x21;
    SND_PROFILE :: 0x22;

    MISC :: 0x28;

/*
 * 0x2e is reserved and should not be used in input drivers.
 * It was used by HID as ABS_MISC+6 and userspace needs to detect if
 * the next ABS_* event is correct or is just ABS_MISC + n.
 * We define here ABS_RESERVED so userspace can rely on it and detect
 * the situation described above.
 */
    RESERVED :: 0x2e;

    MT_SLOT        :: 0x2f;    /* MT slot being modified */
    MT_TOUCH_MAJOR    :: 0x30;    /* Major axis of touching ellipse */
    MT_TOUCH_MINOR    :: 0x31;    /* Minor axis (omit if circular) */
    MT_WIDTH_MAJOR    :: 0x32;    /* Major axis of approaching ellipse */
    MT_WIDTH_MINOR    :: 0x33;    /* Minor axis (omit if circular) */
    MT_ORIENTATION    :: 0x34;    /* Ellipse orientation */
    MT_POSITION_X    :: 0x35;    /* Center X touch position */
    MT_POSITION_Y    :: 0x36;    /* Center Y touch position */
    MT_TOOL_TYPE    :: 0x37;    /* Type of touching device */
    MT_BLOB_ID        :: 0x38;    /* Group a set of packets as a blob */
    MT_TRACKING_ID    :: 0x39;    /* Unique ID of initiated contact */
    MT_PRESSURE        :: 0x3a;    /* Pressure on contact area */
    MT_DISTANCE        :: 0x3b;    /* Contact hover distance */
    MT_TOOL_X        :: 0x3c;    /* Center X tool position */
    MT_TOOL_Y        :: 0x3d;    /* Center Y tool position */

    MAX :: 0x3f;
}

Virtio_Input_Code :: enum u16 {
    KEY_RESERVED                 :: 0;
    KEY_ESC                      :: 1;
    KEY_1                        :: 2;
    KEY_2                        :: 3;
    KEY_3                        :: 4;
    KEY_4                        :: 5;
    KEY_5                        :: 6;
    KEY_6                        :: 7;
    KEY_7                        :: 8;
    KEY_8                        :: 9;
    KEY_9                        :: 10;
    KEY_0                        :: 11;
    KEY_MINUS                    :: 12;
    KEY_EQUAL                    :: 13;
    KEY_BACKSPACE                :: 14;
    KEY_TAB                      :: 15;
    KEY_Q                        :: 16;
    KEY_W                        :: 17;
    KEY_E                        :: 18;
    KEY_R                        :: 19;
    KEY_T                        :: 20;
    KEY_Y                        :: 21;
    KEY_U                        :: 22;
    KEY_I                        :: 23;
    KEY_O                        :: 24;
    KEY_P                        :: 25;
    KEY_LEFTBRACE                :: 26;
    KEY_RIGHTBRACE               :: 27;
    KEY_ENTER                    :: 28;
    KEY_LEFTCTRL                 :: 29;
    KEY_A                        :: 30;
    KEY_S                        :: 31;
    KEY_D                        :: 32;
    KEY_F                        :: 33;
    KEY_G                        :: 34;
    KEY_H                        :: 35;
    KEY_J                        :: 36;
    KEY_K                        :: 37;
    KEY_L                        :: 38;
    KEY_SEMICOLON                :: 39;
    KEY_APOSTROPHE               :: 40;
    KEY_GRAVE                    :: 41;
    KEY_LEFTSHIFT                :: 42;
    KEY_BACKSLASH                :: 43;
    KEY_Z                        :: 44;
    KEY_X                        :: 45;
    KEY_C                        :: 46;
    KEY_V                        :: 47;
    KEY_B                        :: 48;
    KEY_N                        :: 49;
    KEY_M                        :: 50;
    KEY_COMMA                    :: 51;
    KEY_DOT                      :: 52;
    KEY_SLASH                    :: 53;
    KEY_RIGHTSHIFT               :: 54;
    KEY_KPASTERISK               :: 55;
    KEY_LEFTALT                  :: 56;
    KEY_SPACE                    :: 57;
    KEY_CAPSLOCK                 :: 58;
    KEY_F1                       :: 59;
    KEY_F2                       :: 60;
    KEY_F3                       :: 61;
    KEY_F4                       :: 62;
    KEY_F5                       :: 63;
    KEY_F6                       :: 64;
    KEY_F7                       :: 65;
    KEY_F8                       :: 66;
    KEY_F9                       :: 67;
    KEY_F10                      :: 68;
    KEY_NUMLOCK                  :: 69;
    KEY_SCROLLLOCK               :: 70;
    KEY_KP7                      :: 71;
    KEY_KP8                      :: 72;
    KEY_KP9                      :: 73;
    KEY_KPMINUS                  :: 74;
    KEY_KP4                      :: 75;
    KEY_KP5                      :: 76;
    KEY_KP6                      :: 77;
    KEY_KPPLUS                   :: 78;
    KEY_KP1                      :: 79;
    KEY_KP2                      :: 80;
    KEY_KP3                      :: 81;
    KEY_KP0                      :: 82;
    KEY_KPDOT                    :: 83;

    KEY_ZENKAKUHANKAKU           :: 85;
    KEY_102ND                    :: 86;
    KEY_F11                      :: 87;
    KEY_F12                      :: 88;
    KEY_RO                       :: 89;
    KEY_KATAKANA                 :: 90;
    KEY_HIRAGANA                 :: 91;
    KEY_HENKAN                   :: 92;
    KEY_KATAKANAHIRAGANA         :: 93;
    KEY_MUHENKAN                 :: 94;
    KEY_KPJPCOMMA                :: 95;
    KEY_KPENTER                  :: 96;
    KEY_RIGHTCTRL                :: 97;
    KEY_KPSLASH                  :: 98;
    KEY_SYSRQ                    :: 99;
    KEY_RIGHTALT                 :: 100;
    KEY_LINEFEED                 :: 101;
    KEY_HOME                     :: 102;
    KEY_UP                       :: 103;
    KEY_PAGEUP                   :: 104;
    KEY_LEFT                     :: 105;
    KEY_RIGHT                    :: 106;
    KEY_END                      :: 107;
    KEY_DOWN                     :: 108;
    KEY_PAGEDOWN                 :: 109;
    KEY_INSERT                   :: 110;
    KEY_DELETE                   :: 111;
    KEY_MACRO                    :: 112;
    KEY_MUTE                     :: 113;
    KEY_VOLUMEDOWN               :: 114;
    KEY_VOLUMEUP                 :: 115;
    KEY_POWER                    :: 116;    /* SC System Power Down */
    KEY_KPEQUAL                  :: 117;
    KEY_KPPLUSMINUS              :: 118;
    KEY_PAUSE                    :: 119;
    KEY_SCALE                    :: 120;    /* AL Compiz Scale (Expose) */

    KEY_KPCOMMA                  :: 121;
    KEY_HANGEUL                  :: 122;
    KEY_HANGUEL                  :: KEY_HANGEUL;
    KEY_HANJA                    :: 123;
    KEY_YEN                      :: 124;
    KEY_LEFTMETA                 :: 125;
    KEY_RIGHTMETA                :: 126;
    KEY_COMPOSE                  :: 127;

    KEY_STOP                     :: 128;    /* AC Stop */
    KEY_AGAIN                    :: 129;
    KEY_PROPS                    :: 130;    /* AC Properties */
    KEY_UNDO                     :: 131;    /* AC Undo */
    KEY_FRONT                    :: 132;
    KEY_COPY                     :: 133;    /* AC Copy */
    KEY_OPEN                     :: 134;    /* AC Open */
    KEY_PASTE                    :: 135;    /* AC Paste */
    KEY_FIND                     :: 136;    /* AC Search */
    KEY_CUT                      :: 137;    /* AC Cut */
    KEY_HELP                     :: 138;    /* AL Integrated Help Center */
    KEY_MENU                     :: 139;    /* Menu (show menu) */
    KEY_CALC                     :: 140;    /* AL Calculator */
    KEY_SETUP                    :: 141;
    KEY_SLEEP                    :: 142;    /* SC System Sleep */
    KEY_WAKEUP                   :: 143;    /* System Wake Up */
    KEY_FILE                     :: 144;    /* AL Local Machine Browser */
    KEY_SENDFILE                 :: 145;
    KEY_DELETEFILE               :: 146;
    KEY_XFER                     :: 147;
    KEY_PROG1                    :: 148;
    KEY_PROG2                    :: 149;
    KEY_WWW                      :: 150;    /* AL Internet Browser */
    KEY_MSDOS                    :: 151;
    KEY_COFFEE                   :: 152;    /* AL Terminal Lock/Screensaver */
    KEY_SCREENLOCK               :: KEY_COFFEE;
    KEY_ROTATE_DISPLAY           :: 153;    /* Display orientation for e.g. tablets */
    KEY_DIRECTION                :: KEY_ROTATE_DISPLAY;
    KEY_CYCLEWINDOWS             :: 154;
    KEY_MAIL                     :: 155;
    KEY_BOOKMARKS                :: 156;    /* AC Bookmarks */
    KEY_COMPUTER                 :: 157;
    KEY_BACK                     :: 158;    /* AC Back */
    KEY_FORWARD                  :: 159;    /* AC Forward */
    KEY_CLOSECD                  :: 160;
    KEY_EJECTCD                  :: 161;
    KEY_EJECTCLOSECD             :: 162;
    KEY_NEXTSONG                 :: 163;
    KEY_PLAYPAUSE                :: 164;
    KEY_PREVIOUSSONG             :: 165;
    KEY_STOPCD                   :: 166;
    KEY_RECORD                   :: 167;
    KEY_REWIND                   :: 168;
    KEY_PHONE                    :: 169;    /* Media Select Telephone */
    KEY_ISO                      :: 170;
    KEY_CONFIG                   :: 171;    /* AL Consumer Control Configuration */
    KEY_HOMEPAGE                 :: 172;    /* AC Home */
    KEY_REFRESH                  :: 173;    /* AC Refresh */
    KEY_EXIT                     :: 174;    /* AC Exit */
    KEY_MOVE                     :: 175;
    KEY_EDIT                     :: 176;
    KEY_SCROLLUP                 :: 177;
    KEY_SCROLLDOWN               :: 178;
    KEY_KPLEFTPAREN              :: 179;
    KEY_KPRIGHTPAREN             :: 180;
    KEY_NEW                      :: 181;    /* AC New */
    KEY_REDO                     :: 182;    /* AC Redo/Repeat */

    KEY_F13                      :: 183;
    KEY_F14                      :: 184;
    KEY_F15                      :: 185;
    KEY_F16                      :: 186;
    KEY_F17                      :: 187;
    KEY_F18                      :: 188;
    KEY_F19                      :: 189;
    KEY_F20                      :: 190;
    KEY_F21                      :: 191;
    KEY_F22                      :: 192;
    KEY_F23                      :: 193;
    KEY_F24                      :: 194;

    KEY_PLAYCD                   :: 200;
    KEY_PAUSECD                  :: 201;
    KEY_PROG3                    :: 202;
    KEY_PROG4                    :: 203;
    KEY_ALL_APPLICATIONS         :: 204;    /* AC Desktop Show All Applications */
    KEY_DASHBOARD                :: KEY_ALL_APPLICATIONS;
    KEY_SUSPEND                  :: 205;
    KEY_CLOSE                    :: 206;    /* AC Close */
    KEY_PLAY                     :: 207;
    KEY_FASTFORWARD              :: 208;
    KEY_BASSBOOST                :: 209;
    KEY_PRINT                    :: 210;    /* AC Print */
    KEY_HP                       :: 211;
    KEY_CAMERA                   :: 212;
    KEY_SOUND                    :: 213;
    KEY_QUESTION                 :: 214;
    KEY_EMAIL                    :: 215;
    KEY_CHAT                     :: 216;
    KEY_SEARCH                   :: 217;
    KEY_CONNECT                  :: 218;
    KEY_FINANCE                  :: 219;    /* AL Checkbook/Finance */
    KEY_SPORT                    :: 220;
    KEY_SHOP                     :: 221;
    KEY_ALTERASE                 :: 222;
    KEY_CANCEL                   :: 223;    /* AC Cancel */
    KEY_BRIGHTNESSDOWN           :: 224;
    KEY_BRIGHTNESSUP             :: 225;
    KEY_MEDIA                    :: 226;

    KEY_SWITCHVIDEOMODE          :: 227;    /* Cycle between available video
                        outputs (Monitor/LCD/TV-out/etc) */
    KEY_KBDILLUMTOGGLE           :: 228;
    KEY_KBDILLUMDOWN             :: 229;
    KEY_KBDILLUMUP               :: 230;

    KEY_SEND                     :: 231;    /* AC Send */
    KEY_REPLY                    :: 232;    /* AC Reply */
    KEY_FORWARDMAIL              :: 233;    /* AC Forward Msg */
    KEY_SAVE                     :: 234;    /* AC Save */
    KEY_DOCUMENTS                :: 235;

    KEY_BATTERY                  :: 236;

    KEY_BLUETOOTH                :: 237;
    KEY_WLAN                     :: 238;
    KEY_UWB                      :: 239;

    KEY_UNKNOWN                  :: 240;

    KEY_VIDEO_NEXT               :: 241;    /* drive next video source */
    KEY_VIDEO_PREV               :: 242;    /* drive previous video source */
    KEY_BRIGHTNESS_CYCLE         :: 243;    /* brightness up, after max is min */
    KEY_BRIGHTNESS_AUTO          :: 244;    /* Set Auto Brightness: manual
                        brightness control is off,
                        rely on ambient */
    KEY_BRIGHTNESS_ZERO          :: KEY_BRIGHTNESS_AUTO;
    KEY_DISPLAY_OFF              :: 245;    /* display device to off state */

    KEY_WWAN                     :: 246;    /* Wireless WAN (LTE, UMTS, GSM, etc.) */
    KEY_WIMAX                    :: KEY_WWAN;
    KEY_RFKILL                   :: 247;    /* Key that controls all radios */

    KEY_MICMUTE                  :: 248;    /* Mute / unmute the microphone */

    /* Code 255 is reserved for special needs of AT keyboard driver */

    BTN_MISC                     :: 0x100;
    BTN_0                        :: 0x100;
    BTN_1                        :: 0x101;
    BTN_2                        :: 0x102;
    BTN_3                        :: 0x103;
    BTN_4                        :: 0x104;
    BTN_5                        :: 0x105;
    BTN_6                        :: 0x106;
    BTN_7                        :: 0x107;
    BTN_8                        :: 0x108;
    BTN_9                        :: 0x109;

    BTN_MOUSE                    :: 0x110;
    BTN_LEFT                     :: 0x110;
    BTN_RIGHT                    :: 0x111;
    BTN_MIDDLE                   :: 0x112;
    BTN_SIDE                     :: 0x113;
    BTN_EXTRA                    :: 0x114;
    BTN_FORWARD                  :: 0x115;
    BTN_BACK                     :: 0x116;
    BTN_TASK                     :: 0x117;

    BTN_JOYSTICK                 :: 0x120;
    BTN_TRIGGER                  :: 0x120;
    BTN_THUMB                    :: 0x121;
    BTN_THUMB2                   :: 0x122;
    BTN_TOP                      :: 0x123;
    BTN_TOP2                     :: 0x124;
    BTN_PINKIE                   :: 0x125;
    BTN_BASE                     :: 0x126;
    BTN_BASE2                    :: 0x127;
    BTN_BASE3                    :: 0x128;
    BTN_BASE4                    :: 0x129;
    BTN_BASE5                    :: 0x12a;
    BTN_BASE6                    :: 0x12b;
    BTN_DEAD                     :: 0x12f;

    BTN_GAMEPAD                  :: 0x130;
    BTN_SOUTH                    :: 0x130;
    BTN_A                        :: BTN_SOUTH;
    BTN_EAST                     :: 0x131;
    BTN_B                        :: BTN_EAST;
    BTN_C                        :: 0x132;
    BTN_NORTH                    :: 0x133;
    BTN_X                        :: BTN_NORTH;
    BTN_WEST                     :: 0x134;
    BTN_Y                        :: BTN_WEST;
    BTN_Z                        :: 0x135;
    BTN_TL                       :: 0x136;
    BTN_TR                       :: 0x137;
    BTN_TL2                      :: 0x138;
    BTN_TR2                      :: 0x139;
    BTN_SELECT                   :: 0x13a;
    BTN_START                    :: 0x13b;
    BTN_MODE                     :: 0x13c;
    BTN_THUMBL                   :: 0x13d;
    BTN_THUMBR                   :: 0x13e;

    BTN_DIGI                     :: 0x140;
    BTN_TOOL_PEN                 :: 0x140;
    BTN_TOOL_RUBBER              :: 0x141;
    BTN_TOOL_BRUSH               :: 0x142;
    BTN_TOOL_PENCIL              :: 0x143;
    BTN_TOOL_AIRBRUSH            :: 0x144;
    BTN_TOOL_FINGER              :: 0x145;
    BTN_TOOL_MOUSE               :: 0x146;
    BTN_TOOL_LENS                :: 0x147;
    BTN_TOOL_QUINTTAP            :: 0x148;    /* Five fingers on trackpad */
    BTN_STYLUS3                  :: 0x149;
    BTN_TOUCH                    :: 0x14a;
    BTN_STYLUS                   :: 0x14b;
    BTN_STYLUS2                  :: 0x14c;
    BTN_TOOL_DOUBLETAP           :: 0x14d;
    BTN_TOOL_TRIPLETAP           :: 0x14e;
    BTN_TOOL_QUADTAP             :: 0x14f;    /* Four fingers on trackpad */

    BTN_WHEEL                    :: 0x150;
    BTN_GEAR_DOWN                :: 0x150;
    BTN_GEAR_UP                  :: 0x151;

    KEY_OK                       :: 0x160;
    KEY_SELECT                   :: 0x161;
    KEY_GOTO                     :: 0x162;
    KEY_CLEAR                    :: 0x163;
    KEY_POWER2                   :: 0x164;
    KEY_OPTION                   :: 0x165;
    KEY_INFO                     :: 0x166;    /* AL OEM Features/Tips/Tutorial */
    KEY_TIME                     :: 0x167;
    KEY_VENDOR                   :: 0x168;
    KEY_ARCHIVE                  :: 0x169;
    KEY_PROGRAM                  :: 0x16a;    /* Media Select Program Guide */
    KEY_CHANNEL                  :: 0x16b;
    KEY_FAVORITES                :: 0x16c;
    KEY_EPG                      :: 0x16d;
    KEY_PVR                      :: 0x16e;    /* Media Select Home */
    KEY_MHP                      :: 0x16f;
    KEY_LANGUAGE                 :: 0x170;
    KEY_TITLE                    :: 0x171;
    KEY_SUBTITLE                 :: 0x172;
    KEY_ANGLE                    :: 0x173;
    KEY_FULL_SCREEN              :: 0x174;    /* AC View Toggle */
    KEY_ZOOM                     :: KEY_FULL_SCREEN;
    KEY_MODE                     :: 0x175;
    KEY_KEYBOARD                 :: 0x176;
    KEY_ASPECT_RATIO             :: 0x177;    /* HUTRR37: Aspect */
    KEY_SCREEN                   :: KEY_ASPECT_RATIO;
    KEY_PC                       :: 0x178;    /* Media Select Computer */
    KEY_TV                       :: 0x179;    /* Media Select TV */
    KEY_TV2                      :: 0x17a;    /* Media Select Cable */
    KEY_VCR                      :: 0x17b;    /* Media Select VCR */
    KEY_VCR2                     :: 0x17c;    /* VCR Plus */
    KEY_SAT                      :: 0x17d;    /* Media Select Satellite */
    KEY_SAT2                     :: 0x17e;
    KEY_CD                       :: 0x17f;    /* Media Select CD */
    KEY_TAPE                     :: 0x180;    /* Media Select Tape */
    KEY_RADIO                    :: 0x181;
    KEY_TUNER                    :: 0x182;    /* Media Select Tuner */
    KEY_PLAYER                   :: 0x183;
    KEY_TEXT                     :: 0x184;
    KEY_DVD                      :: 0x185;    /* Media Select DVD */
    KEY_AUX                      :: 0x186;
    KEY_MP3                      :: 0x187;
    KEY_AUDIO                    :: 0x188;    /* AL Audio Browser */
    KEY_VIDEO                    :: 0x189;    /* AL Movie Browser */
    KEY_DIRECTORY                :: 0x18a;
    KEY_LIST                     :: 0x18b;
    KEY_MEMO                     :: 0x18c;    /* Media Select Messages */
    KEY_CALENDAR                 :: 0x18d;
    KEY_RED                      :: 0x18e;
    KEY_GREEN                    :: 0x18f;
    KEY_YELLOW                   :: 0x190;
    KEY_BLUE                     :: 0x191;
    KEY_CHANNELUP                :: 0x192;    /* Channel Increment */
    KEY_CHANNELDOWN              :: 0x193;    /* Channel Decrement */
    KEY_FIRST                    :: 0x194;
    KEY_LAST                     :: 0x195;    /* Recall Last */
    KEY_AB                       :: 0x196;
    KEY_NEXT                     :: 0x197;
    KEY_RESTART                  :: 0x198;
    KEY_SLOW                     :: 0x199;
    KEY_SHUFFLE                  :: 0x19a;
    KEY_BREAK                    :: 0x19b;
    KEY_PREVIOUS                 :: 0x19c;
    KEY_DIGITS                   :: 0x19d;
    KEY_TEEN                     :: 0x19e;
    KEY_TWEN                     :: 0x19f;
    KEY_VIDEOPHONE               :: 0x1a0;    /* Media Select Video Phone */
    KEY_GAMES                    :: 0x1a1;    /* Media Select Games */
    KEY_ZOOMIN                   :: 0x1a2;    /* AC Zoom In */
    KEY_ZOOMOUT                  :: 0x1a3;    /* AC Zoom Out */
    KEY_ZOOMRESET                :: 0x1a4;    /* AC Zoom */
    KEY_WORDPROCESSOR            :: 0x1a5;    /* AL Word Processor */
    KEY_EDITOR                   :: 0x1a6;    /* AL Text Editor */
    KEY_SPREADSHEET              :: 0x1a7;    /* AL Spreadsheet */
    KEY_GRAPHICSEDITOR           :: 0x1a8;    /* AL Graphics Editor */
    KEY_PRESENTATION             :: 0x1a9;    /* AL Presentation App */
    KEY_DATABASE                 :: 0x1aa;    /* AL Database App */
    KEY_NEWS                     :: 0x1ab;    /* AL Newsreader */
    KEY_VOICEMAIL                :: 0x1ac;    /* AL Voicemail */
    KEY_ADDRESSBOOK              :: 0x1ad;    /* AL Contacts/Address Book */
    KEY_MESSENGER                :: 0x1ae;    /* AL Instant Messaging */
    KEY_DISPLAYTOGGLE            :: 0x1af;    /* Turn display (LCD) on and off */
    KEY_BRIGHTNESS_TOGGLE        :: KEY_DISPLAYTOGGLE;
    KEY_SPELLCHECK               :: 0x1b0;   /* AL Spell Check */
    KEY_LOGOFF                   :: 0x1b1;   /* AL Logoff */

    KEY_DOLLAR                   :: 0x1b2;
    KEY_EURO                     :: 0x1b3;

    KEY_FRAMEBACK                :: 0x1b4;    /* Consumer - transport controls */
    KEY_FRAMEFORWARD             :: 0x1b5;
    KEY_CONTEXT_MENU             :: 0x1b6;    /* GenDesc - system context menu */
    KEY_MEDIA_REPEAT             :: 0x1b7;    /* Consumer - transport control */
    KEY_10CHANNELSUP             :: 0x1b8;    /* 10 channels up (10+) */
    KEY_10CHANNELSDOWN           :: 0x1b9;    /* 10 channels down (10-) */
    KEY_IMAGES                   :: 0x1ba;    /* AL Image Browser */
    KEY_NOTIFICATION_CENTER      :: 0x1bc;    /* Show/hide the notification center */
    KEY_PICKUP_PHONE             :: 0x1bd;    /* Answer incoming call */
    KEY_HANGUP_PHONE             :: 0x1be;    /* Decline incoming call */
    KEY_LINK_PHONE               :: 0x1bf;   /* AL Phone Syncing */

    KEY_DEL_EOL                  :: 0x1c0;
    KEY_DEL_EOS                  :: 0x1c1;
    KEY_INS_LINE                 :: 0x1c2;
    KEY_DEL_LINE                 :: 0x1c3;

    KEY_FN                       :: 0x1d0;
    KEY_FN_ESC                   :: 0x1d1;
    KEY_FN_F1                    :: 0x1d2;
    KEY_FN_F2                    :: 0x1d3;
    KEY_FN_F3                    :: 0x1d4;
    KEY_FN_F4                    :: 0x1d5;
    KEY_FN_F5                    :: 0x1d6;
    KEY_FN_F6                    :: 0x1d7;
    KEY_FN_F7                    :: 0x1d8;
    KEY_FN_F8                    :: 0x1d9;
    KEY_FN_F9                    :: 0x1da;
    KEY_FN_F10                   :: 0x1db;
    KEY_FN_F11                   :: 0x1dc;
    KEY_FN_F12                   :: 0x1dd;
    KEY_FN_1                     :: 0x1de;
    KEY_FN_2                     :: 0x1df;
    KEY_FN_D                     :: 0x1e0;
    KEY_FN_E                     :: 0x1e1;
    KEY_FN_F                     :: 0x1e2;
    KEY_FN_S                     :: 0x1e3;
    KEY_FN_B                     :: 0x1e4;
    KEY_FN_RIGHT_SHIFT           :: 0x1e5;

    KEY_BRL_DOT1                 :: 0x1f1;
    KEY_BRL_DOT2                 :: 0x1f2;
    KEY_BRL_DOT3                 :: 0x1f3;
    KEY_BRL_DOT4                 :: 0x1f4;
    KEY_BRL_DOT5                 :: 0x1f5;
    KEY_BRL_DOT6                 :: 0x1f6;
    KEY_BRL_DOT7                 :: 0x1f7;
    KEY_BRL_DOT8                 :: 0x1f8;
    KEY_BRL_DOT9                 :: 0x1f9;
    KEY_BRL_DOT10                :: 0x1fa;

    KEY_NUMERIC_0                :: 0x200;    /* used by phones, remote controls, */
    KEY_NUMERIC_1                :: 0x201;    /* and other keypads */
    KEY_NUMERIC_2                :: 0x202;
    KEY_NUMERIC_3                :: 0x203;
    KEY_NUMERIC_4                :: 0x204;
    KEY_NUMERIC_5                :: 0x205;
    KEY_NUMERIC_6                :: 0x206;
    KEY_NUMERIC_7                :: 0x207;
    KEY_NUMERIC_8                :: 0x208;
    KEY_NUMERIC_9                :: 0x209;
    KEY_NUMERIC_STAR             :: 0x20a;
    KEY_NUMERIC_POUND            :: 0x20b;
    KEY_NUMERIC_A                :: 0x20c;    /* Phone key A - HUT Telephony 0xb9 */
    KEY_NUMERIC_B                :: 0x20d;
    KEY_NUMERIC_C                :: 0x20e;
    KEY_NUMERIC_D                :: 0x20f;

    KEY_CAMERA_FOCUS             :: 0x210;
    KEY_WPS_BUTTON               :: 0x211;    /* WiFi Protected Setup key */

    KEY_TOUCHPAD_TOGGLE          :: 0x212;    /* Request switch touchpad on or off */
    KEY_TOUCHPAD_ON              :: 0x213;
    KEY_TOUCHPAD_OFF             :: 0x214;

    KEY_CAMERA_ZOOMIN            :: 0x215;
    KEY_CAMERA_ZOOMOUT           :: 0x216;
    KEY_CAMERA_UP                :: 0x217;
    KEY_CAMERA_DOWN              :: 0x218;
    KEY_CAMERA_LEFT              :: 0x219;
    KEY_CAMERA_RIGHT             :: 0x21a;

    KEY_ATTENDANT_ON             :: 0x21b;
    KEY_ATTENDANT_OFF            :: 0x21c;
    KEY_ATTENDANT_TOGGLE         :: 0x21d;    /* Attendant call on or off */
    KEY_LIGHTS_TOGGLE            :: 0x21e;    /* Reading light on or off */

    BTN_DPAD_UP                  :: 0x220;
    BTN_DPAD_DOWN                :: 0x221;
    BTN_DPAD_LEFT                :: 0x222;
    BTN_DPAD_RIGHT               :: 0x223;

    BTN_GRIPL                    :: 0x224;
    BTN_GRIPR                    :: 0x225;
    BTN_GRIPL2                   :: 0x226;
    BTN_GRIPR2                   :: 0x227;

    KEY_ALS_TOGGLE               :: 0x230;    /* Ambient light sensor */
    KEY_ROTATE_LOCK_TOGGLE       :: 0x231;    /* Display rotation lock */
    KEY_REFRESH_RATE_TOGGLE      :: 0x232;    /* Display refresh rate toggle */

    KEY_BUTTONCONFIG             :: 0x240;    /* AL Button Configuration */
    KEY_TASKMANAGER              :: 0x241;    /* AL Task/Project Manager */
    KEY_JOURNAL                  :: 0x242;    /* AL Log/Journal/Timecard */
    KEY_CONTROLPANEL             :: 0x243;    /* AL Control Panel */
    KEY_APPSELECT                :: 0x244;    /* AL Select Task/Application */
    KEY_SCREENSAVER              :: 0x245;    /* AL Screen Saver */
    KEY_VOICECOMMAND             :: 0x246;    /* Listening Voice Command */
    KEY_ASSISTANT                :: 0x247;    /* AL Context-aware desktop assistant */
    KEY_KBD_LAYOUT_NEXT          :: 0x248;    /* AC Next Keyboard Layout Select */
    KEY_EMOJI_PICKER             :: 0x249;    /* Show/hide emoji picker (HUTRR101) */
    KEY_DICTATE                  :: 0x24a;    /* Start or Stop Voice Dictation Session (HUTRR99) */
    KEY_CAMERA_ACCESS_ENABLE     :: 0x24b;    /* Enables programmatic access to camera devices. (HUTRR72) */
    KEY_CAMERA_ACCESS_DISABLE    :: 0x24c;    /* Disables programmatic access to camera devices. (HUTRR72) */
    KEY_CAMERA_ACCESS_TOGGLE     :: 0x24d;    /* Toggles the current state of the camera access control. (HUTRR72) */
    KEY_ACCESSIBILITY            :: 0x24e;    /* Toggles the system bound accessibility UI/command (HUTRR116) */
    KEY_DO_NOT_DISTURB           :: 0x24f;    /* Toggles the system-wide "Do Not Disturb" control (HUTRR94)*/

    KEY_BRIGHTNESS_MIN           :: 0x250;    /* Set Brightness to Minimum */
    KEY_BRIGHTNESS_MAX           :: 0x251;    /* Set Brightness to Maximum */

    /*
    * Keycodes for hotkeys toggling the electronic privacy screen found on some
    * laptops on/off. Note when the embedded-controller turns on/off the eprivacy
    * screen itself then the state should be reported through drm connecter props:
    * https://www.kernel.org/doc/html/latest/gpu/drm-kms.html#standard-connector-properties
    * Except when implementing the drm connecter properties API is not possible
    * because e.g. the firmware does not allow querying the presence and/or status
    * of the eprivacy screen at boot.
    */
    KEY_EPRIVACY_SCREEN_ON       :: 0x252;
    KEY_EPRIVACY_SCREEN_OFF      :: 0x253;

    KEY_KBDINPUTASSIST_PREV      :: 0x260;
    KEY_KBDINPUTASSIST_NEXT      :: 0x261;
    KEY_KBDINPUTASSIST_PREVGROUP :: 0x262;
    KEY_KBDINPUTASSIST_NEXTGROUP :: 0x263;
    KEY_KBDINPUTASSIST_ACCEPT    :: 0x264;
    KEY_KBDINPUTASSIST_CANCEL    :: 0x265;

    /* Diagonal movement keys */
    KEY_RIGHT_UP                 :: 0x266;
    KEY_RIGHT_DOWN               :: 0x267;
    KEY_LEFT_UP                  :: 0x268;
    KEY_LEFT_DOWN                :: 0x269;

    KEY_ROOT_MENU                :: 0x26a; /* Show Device's Root Menu */
    /* Show Top Menu of the Media (e.g. DVD) */
    KEY_MEDIA_TOP_MENU           :: 0x26b;
    KEY_NUMERIC_11               :: 0x26c;
    KEY_NUMERIC_12               :: 0x26d;
    /*
    * Toggle Audio Description: refers to an audio service that helps blind and
    * visually impaired consumers understand the action in a program. Note: in
    * some countries this is referred to as "Video Description".
    */
    KEY_AUDIO_DESC               :: 0x26e;
    KEY_3D_MODE                  :: 0x26f;
    KEY_NEXT_FAVORITE            :: 0x270;
    KEY_STOP_RECORD              :: 0x271;
    KEY_PAUSE_RECORD             :: 0x272;
    KEY_VOD                      :: 0x273; /* Video on Demand */
    KEY_UNMUTE                   :: 0x274;
    KEY_FASTREVERSE              :: 0x275;
    KEY_SLOWREVERSE              :: 0x276;
    /*
    * Control a data application associated with the currently viewed channel,
    * e.g. teletext or data broadcast application (MHEG, MHP, HbbTV, etc.)
    */
    KEY_DATA                     :: 0x277;
    KEY_ONSCREEN_KEYBOARD        :: 0x278;
    /* Electronic privacy screen control */
    KEY_PRIVACY_SCREEN_TOGGLE    :: 0x279;

    /* Select an area of screen to be copied */
    KEY_SELECTIVE_SCREENSHOT     :: 0x27a;

    /* Move the focus to the next or previous user controllable element within a UI container */
    KEY_NEXT_ELEMENT             :: 0x27b;
    KEY_PREVIOUS_ELEMENT         :: 0x27c;

    /* Toggle Autopilot engagement */
    KEY_AUTOPILOT_ENGAGE_TOGGLE  :: 0x27d;

    /* Shortcut Keys */
    KEY_MARK_WAYPOINT            :: 0x27e;
    KEY_SOS                      :: 0x27f;
    KEY_NAV_CHART                :: 0x280;
    KEY_FISHING_CHART            :: 0x281;
    KEY_SINGLE_RANGE_RADAR       :: 0x282;
    KEY_DUAL_RANGE_RADAR         :: 0x283;
    KEY_RADAR_OVERLAY            :: 0x284;
    KEY_TRADITIONAL_SONAR        :: 0x285;
    KEY_CLEARVU_SONAR            :: 0x286;
    KEY_SIDEVU_SONAR             :: 0x287;
    KEY_NAV_INFO                 :: 0x288;
    KEY_BRIGHTNESS_MENU          :: 0x289;

    /*
    * Some keyboards have keys which do not have a defined meaning, these keys
    * are intended to be programmed / bound to macros by the user. For most
    * keyboards with these macro-keys the key-sequence to inject, or action to
    * take, is all handled by software on the host side. So from the kernel's
    * point of view these are just normal keys.
    *
    * The KEY_MACRO# codes below are intended for such keys, which may be labeled
    * e.g. G1-G18, or S1 - S30. The KEY_MACRO# codes MUST NOT be used for keys
    * where the marking on the key does indicate a defined meaning / purpose.
    *
    * The KEY_MACRO# codes MUST also NOT be used as fallback for when no existing
    * KEY_FOO define matches the marking / purpose. In this case a new KEY_FOO
    * define MUST be added.
    */
    KEY_MACRO1                   :: 0x290;
    KEY_MACRO2                   :: 0x291;
    KEY_MACRO3                   :: 0x292;
    KEY_MACRO4                   :: 0x293;
    KEY_MACRO5                   :: 0x294;
    KEY_MACRO6                   :: 0x295;
    KEY_MACRO7                   :: 0x296;
    KEY_MACRO8                   :: 0x297;
    KEY_MACRO9                   :: 0x298;
    KEY_MACRO10                  :: 0x299;
    KEY_MACRO11                  :: 0x29a;
    KEY_MACRO12                  :: 0x29b;
    KEY_MACRO13                  :: 0x29c;
    KEY_MACRO14                  :: 0x29d;
    KEY_MACRO15                  :: 0x29e;
    KEY_MACRO16                  :: 0x29f;
    KEY_MACRO17                  :: 0x2a0;
    KEY_MACRO18                  :: 0x2a1;
    KEY_MACRO19                  :: 0x2a2;
    KEY_MACRO20                  :: 0x2a3;
    KEY_MACRO21                  :: 0x2a4;
    KEY_MACRO22                  :: 0x2a5;
    KEY_MACRO23                  :: 0x2a6;
    KEY_MACRO24                  :: 0x2a7;
    KEY_MACRO25                  :: 0x2a8;
    KEY_MACRO26                  :: 0x2a9;
    KEY_MACRO27                  :: 0x2aa;
    KEY_MACRO28                  :: 0x2ab;
    KEY_MACRO29                  :: 0x2ac;
    KEY_MACRO30                  :: 0x2ad;

    /*
    * Some keyboards with the macro-keys described above have some extra keys
    * for controlling the host-side software responsible for the macro handling:
    * -A macro recording start/stop key. Note that not all keyboards which emit
    *  KEY_MACRO_RECORD_START will also emit KEY_MACRO_RECORD_STOP if
    *  KEY_MACRO_RECORD_STOP is not advertised, then KEY_MACRO_RECORD_START
    *  should be interpreted as a recording start/stop toggle;
    * -Keys for switching between different macro (pre)sets, either a key for
    *  cycling through the configured presets or keys to directly select a preset.
    */
    KEY_MACRO_RECORD_START       :: 0x2b0;
    KEY_MACRO_RECORD_STOP        :: 0x2b1;
    KEY_MACRO_PRESET_CYCLE       :: 0x2b2;
    KEY_MACRO_PRESET1            :: 0x2b3;
    KEY_MACRO_PRESET2            :: 0x2b4;
    KEY_MACRO_PRESET3            :: 0x2b5;

    /*
    * Some keyboards have a buildin LCD panel where the contents are controlled
    * by the host. Often these have a number of keys directly below the LCD
    * intended for controlling a menu shown on the LCD. These keys often don't
    * have any labeling so we just name them KEY_KBD_LCD_MENU#
    */
    KEY_KBD_LCD_MENU1            :: 0x2b8;
    KEY_KBD_LCD_MENU2            :: 0x2b9;
    KEY_KBD_LCD_MENU3            :: 0x2ba;
    KEY_KBD_LCD_MENU4            :: 0x2bb;
    KEY_KBD_LCD_MENU5            :: 0x2bc;

    /* Performance Boost key (Alienware)/G-Mode key (Dell) */
    KEY_PERFORMANCE              :: 0x2bd;

    BTN_TRIGGER_HAPPY            :: 0x2c0;
    BTN_TRIGGER_HAPPY1           :: 0x2c0;
    BTN_TRIGGER_HAPPY2           :: 0x2c1;
    BTN_TRIGGER_HAPPY3           :: 0x2c2;
    BTN_TRIGGER_HAPPY4           :: 0x2c3;
    BTN_TRIGGER_HAPPY5           :: 0x2c4;
    BTN_TRIGGER_HAPPY6           :: 0x2c5;
    BTN_TRIGGER_HAPPY7           :: 0x2c6;
    BTN_TRIGGER_HAPPY8           :: 0x2c7;
    BTN_TRIGGER_HAPPY9           :: 0x2c8;
    BTN_TRIGGER_HAPPY10          :: 0x2c9;
    BTN_TRIGGER_HAPPY11          :: 0x2ca;
    BTN_TRIGGER_HAPPY12          :: 0x2cb;
    BTN_TRIGGER_HAPPY13          :: 0x2cc;
    BTN_TRIGGER_HAPPY14          :: 0x2cd;
    BTN_TRIGGER_HAPPY15          :: 0x2ce;
    BTN_TRIGGER_HAPPY16          :: 0x2cf;
    BTN_TRIGGER_HAPPY17          :: 0x2d0;
    BTN_TRIGGER_HAPPY18          :: 0x2d1;
    BTN_TRIGGER_HAPPY19          :: 0x2d2;
    BTN_TRIGGER_HAPPY20          :: 0x2d3;
    BTN_TRIGGER_HAPPY21          :: 0x2d4;
    BTN_TRIGGER_HAPPY22          :: 0x2d5;
    BTN_TRIGGER_HAPPY23          :: 0x2d6;
    BTN_TRIGGER_HAPPY24          :: 0x2d7;
    BTN_TRIGGER_HAPPY25          :: 0x2d8;
    BTN_TRIGGER_HAPPY26          :: 0x2d9;
    BTN_TRIGGER_HAPPY27          :: 0x2da;
    BTN_TRIGGER_HAPPY28          :: 0x2db;
    BTN_TRIGGER_HAPPY29          :: 0x2dc;
    BTN_TRIGGER_HAPPY30          :: 0x2dd;
    BTN_TRIGGER_HAPPY31          :: 0x2de;
    BTN_TRIGGER_HAPPY32          :: 0x2df;
    BTN_TRIGGER_HAPPY33          :: 0x2e0;
    BTN_TRIGGER_HAPPY34          :: 0x2e1;
    BTN_TRIGGER_HAPPY35          :: 0x2e2;
    BTN_TRIGGER_HAPPY36          :: 0x2e3;
    BTN_TRIGGER_HAPPY37          :: 0x2e4;
    BTN_TRIGGER_HAPPY38          :: 0x2e5;
    BTN_TRIGGER_HAPPY39          :: 0x2e6;
    BTN_TRIGGER_HAPPY40          :: 0x2e7;

    /* We avoid low common keys in module aliases so they don't get huge. */
    KEY_MIN_INTERESTING          :: KEY_MUTE;
}

Virtio_Input_Device :: struct {
    #as using device: Virtio_Device;
    config: *Virtio_Input_Config;
    event_queue: Virtio_Queue;
    status_queue: Virtio_Queue;

    abs_mapping: []Virtio_Input_Absinfo;
    event_buffers: []Virtio_Input_Event;
}

input_device: Virtio_Input_Device;

virtio_input_isr_handler :: () {
    isr := atomic_swap(input_device.isr, 0);

    // if isr & 2 {
    //     i := 0;
    //     while i < 2 {
    //         defer i += 1;
    //         input_device.event_queue.descriptors[i].address = cast(u64)lookup_address(*input_device.event_buffers[i]);
    //         input_device.event_queue.descriptors[i].len = size_of(Virtio_Input_Event);
    //         input_device.event_queue.descriptors[i].flags = .WRITE;

    //         input_device.event_queue.available.*[input_device.event_queue.available.idx % input_device.event_queue.queue_size] = cast(u16)i;
    //         input_device.event_queue.available.idx += 1; // this is supposed to overflow
    //     }
    //     #asm { mfence; };
    //     virtio_notify(*input_device.event_queue);
    //     return;
    // }

    event_buffers_paddr := lookup_address(input_device.event_buffers.data);
    // for :descriptorss input_device.event_queue {
    //     event := cast(*Virtio_Input_Event)it.address;
    //     if event {
    //         print("desc: %\n", input_device.event_buffers[(event - event_buffers_paddr) / #run align_of(Virtio_Input_Event)]);
    //     }
    // }

    if isr & 1 {
        i : u64 = input_device.event_queue.last_used_index;
        while i < input_device.event_queue.used.idx {
            defer i += 1;
            idx := i % input_device.event_queue.queue_size;
            used := input_device.event_queue.used.*[idx];
            desc := input_device.event_queue.descriptors[used.id];
            event := *input_device.event_buffers[(cast(*Virtio_Input_Event)desc.address - event_buffers_paddr) / #run align_of(Virtio_Input_Event)];
            virtio_handle_input_event(event);

            input_device.event_queue.available.*[input_device.event_queue.available.idx % input_device.event_queue.queue_size] = cast(u16)input_device.event_queue.used.*[idx].id;
            input_device.event_queue.available.idx += 1; // this is supposed to overflow
        }

        input_device.event_queue.last_used_index = input_device.event_queue.used.idx;

        #asm { mfence; };
    }

    // virtio_notify(*input_device.event_queue);
}

virtio_handle_input_event :: (input_event: *Virtio_Input_Event) {
    type := cast(Virtio_Input_Event_Type)input_event.type;
    if type == {
        case .KEY;
            code := cast(Virtio_Input_Code)input_event.code;
            if code == {
                case .BTN_LEFT;
                    mouse_left_down = cast(bool)input_event.value;
                    mouse_dirty = true;
            }
        case .ABS;
            code := cast(Virtio_Input_Absolute)input_event.code;
            info := input_device.abs_mapping[input_event.code];
            screen_size := dadapter.get_size(dadapter);

            value := input_event.value;
            if value < 0 value = 0;
            if code == {
                case .X;
                    mouse_x = cast(s32)(cast(u64)value * cast(u64)(screen_size.width - 1) / cast(u64)info.max);
                    mouse_dirty = true;
                case .Y;
                    mouse_y = cast(s32)(cast(u64)value * cast(u64)(screen_size.height - 1) / cast(u64)info.max);
                    mouse_dirty = true;
            }
        case .SYN;
    }
}

do_virtio_input_stuff :: (pci_device: *Pci_Device) {
    device: Virtio_Input_Device;
    pci_enumerate_capabilities(pci_device, #code {
        cap := cast(*Virtio_Pci_Capability)it;
        if cap.cap_vndr != 9 continue;
        if cap.cfg_type == {
            case .COMMON_CFG;
                bar := virtio_get_bar(pci_device, *device, cap.bar);
                device.common_cfg = cast(*Virtio_Pci_Common_Cfg)(bar + cap.offset);
            case .NOTIFY_CFG;
                bar := virtio_get_bar(pci_device, *device, cap.bar);
                device.notify_capability = cast(*Virtio_Notify_Capability)cap;
            case .DEVICE_CFG;
                bar := virtio_get_bar(pci_device, *device, cap.bar);
                device.config = cast(*Virtio_Input_Config)(bar + cap.offset);

            case .ISR_CFG;
                bar := virtio_get_bar(pci_device, *device, cap.bar);
                device.isr = cast(*u32)(bar + cap.offset);
        }
    });


    register_irq_handler(pci_device.header_type_0.interrupt_line, virtio_input_isr_handler);
    virtio_device_init(*device);

    device.event_queue = virtio_create_queue(*device, pci_device, 0);
    device.status_queue = virtio_create_queue(*device, pci_device, 1);

    device.common_cfg.queue_select = 0;
    device.common_cfg.device_status |= .DRIVER_OK;



    {
    device.config.select = .ID_NAME;
    device.config.subsel = 0;
    s := array_view(device.config.u.str, 0, cast(s64)device.config.size);
    str := string.{ s.count, s.data };
    print("INPUT DEVICE: %\n", str);
    }

    {
    device.config.select = .ID_SERIAL;
    device.config.subsel = 0;
    s := array_view(device.config.u.str, 0, cast(s64)device.config.size);
    // str := string.{ s.count, s.data };
    print("INPUT DEVICE SERIAL: %\n", s);
    }

    device.config.select = .ID_DEVIDS;
    device.config.subsel = 0;
    print("INPUT DEVICE DEVIDS: %\n", device.config.u.ids);


    {
    device.config.select = .PROP_BITS;
    device.config.subsel = 0;
    s := array_view(device.config.u.bitmap, 0, cast(s64)device.config.size);
    print("INPUT DEVICE PROPBITS: %\n", s);
    }

    {
    for Virtio_Input_Event_Type.SYN .. Virtio_Input_Event_Type.FF_STATU {
        device.config.select = .EV_BITS;
        device.config.subsel = cast(u8)it;
        if !device.config.size continue;
        bit_array: Bit_Array = .{ slots=.{  (device.config.size.(s64) * 8 + size_of(s64) - 1) / size_of(s64), xx *device.config.u.bitmap[0]  }, count=device.config.size.(int) * 8 };
        print("INPUT DEVICE EVENT %: %\n", it, device.config.size);
        for bit_array {
            if it {
                code := it_index.(Virtio_Input_Code);
                print("   %\n", code);
            }
        }
    }
    }

    {
    device.abs_mapping = New([Virtio_Input_Absolute.MAX - 1]Virtio_Input_Absinfo).*;
    for Virtio_Input_Absolute.X .. Virtio_Input_Absolute.MAX - 1 {
        device.config.select = .ABS_INFO;
        device.config.subsel = cast(u8)it;
        if !device.config.size continue;
        device.abs_mapping[it] = device.config.u.abs;
        // s := array_view(device.config.u.bitmap, 0, cast(s64)device.config.size);
        print("INPUT DEVICE ABS %: %\n", it, device.config.u.abs);
    }
    }




    events: [..]Virtio_Input_Event;
    array_resize(*events, device.event_queue.queue_size);
    device.event_buffers = events;

    i := 0;
    while i < device.event_queue.queue_size {
        defer i += 1;
        device.event_queue.descriptors[i].address = cast(u64)lookup_address(*events[i]);
        device.event_queue.descriptors[i].len = size_of(Virtio_Input_Event);
        device.event_queue.descriptors[i].flags = .WRITE;

        device.event_queue.available.*[device.event_queue.available.idx % device.event_queue.queue_size] = cast(u16)i;
        device.event_queue.available.idx += 1; // this is supposed to overflow
    }
    #asm { mfence; };
    virtio_notify(*device.event_queue);






    input_device = device;
}

#scope_file
#import "Basic";
#import "Kernel";
#import "X86";
#import "Bit_Array";