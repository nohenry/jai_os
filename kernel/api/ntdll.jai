
syscall :: ($n: u32) #expand {
    #bytes .[
        0xba, (n >> 0) & 0xFF, (n >> 8) & 0xFF, (n >> 16) & 0xFF, (n >> 24) & 0xFF, // mov rdx, 0
        0x0f, 0x05, // syscall
    ];
}

#program_export
NtCreateFile :: () #c_call {
    
}
