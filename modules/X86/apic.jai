
PIC1_COMMAND :: 0x20;
PIC1_DATA    :: 0x21;
PIC2_COMMAND :: 0xA0;
PIC2_DATA    :: 0xA1;

ICW1_ICW4       :: 0x01; /* Indicates that ICW4 will be present */
ICW1_SINGLE     :: 0x02; /* Single (cascade) mode */
ICW1_INTERVAL4  :: 0x04; /* Call address interval 4 (8) */
ICW1_LEVEL      :: 0x08; /* Level triggered (edge) mode */
ICW1_INIT       :: 0x10; /* Initialization - required! */

ICW4_8086       :: 0x01; /* 8086/88 (MCS-80/85) mode */
ICW4_AUTO       :: 0x02; /* Auto (normal) EOI */
ICW4_BUF_SLAVE  :: 0x08; /* Buffered mode/slave */
ICW4_BUF_MASTER :: 0x0C; /* Buffered mode/master */
ICW4_SFNM       :: 0x10; /* Special fully nested (not) */

CASCADE_IRQ :: 2;

init_pic :: () {
    out(PIC1_COMMAND, ICW1_INIT | ICW1_ICW4);
    out(PIC2_COMMAND, ICW1_INIT | ICW1_ICW4);
    out(PIC1_DATA, 0x20);
    out(PIC2_DATA, 0x28);
    out(PIC1_DATA, 1 << CASCADE_IRQ);
    out(PIC2_DATA, 2);
    out(PIC1_DATA, ICW4_8086);
    out(PIC2_DATA, ICW4_8086);

    out(PIC1_DATA, 0);
    out(PIC2_DATA, 0);
}

pic_eoi :: inline (irq: u64) {
    if irq >= 8 {
        out(PIC2_COMMAND, 0x20);
    }
    out(PIC1_COMMAND, 0x20);
}

init_pit :: () {
    out(0x43, 0x34); // channel 0, lobyte/hibyte rate generator
    reload : u16 = 10000;
    out(0x40, cast,no_check(u8)(reload & 0xFF));
    out(0x40, cast,no_check(u8)(reload >> 8));
}
