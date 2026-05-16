
// #ifdef FUNCTIONS_SYSV
    // #define arg0 rdi
    // #define arg1 rsi
    // #define arg2 rdx
    // #define arg2w dx
    // #define arg3 rdx
// #elif FUNCTIONS_WIN64
    #define arg0 rcx
    #define arg1 rdx
    #define arg2 r8
    #define arg2w r8w
    #define arg3 r9
// #endif

.global call_kernel_main
call_kernel_main:
    mov rax, arg0
    mov arg0, 1
    // mov arg1, arg1
    mov r11, [rsp]
    mov rsp, arg2
    push r11
    jmp rax

.global flush_page
flush_page:
    invlpg [arg0]
    ret

.global read_cr3
read_cr3:
    mov rax, cr3
    ret

.global write_cr3
write_cr3:
    mov cr3, arg0
    ret

.global read_rip
read_rip:
    lea rax, [rip]
    ret

.global read_rsp
read_rsp:
    mov rax, rsp
    ret

.global read_msr
read_msr:
    xor eax, eax
    // #ifdef FUNCTIONS_SYSV
    //     mov rcx, arg0
    // #endif
    rdmsr
    shl rdx, 32
    or rax, rdx
    ret

.global write_msr
write_msr:
    // #ifdef FUNCTIONS_SYSV
    //     mov rcx, arg0
    //     mov rdx, arg1
    // #endif
    mov eax, edx
    shr rdx, 32
    wrmsr
    ret

.global read_gs
read_gs:
    lea rax, gs:[0]
    ret

.global load_idt
load_idt:
    lidt [arg0]
    ret

.global load_gdt
load_gdt:
    lgdt [arg0]
    ret

.global load_selectors
load_selectors:
    mov ss, arg0
    mov ds, arg0
    mov gs, arg0
    mov es, arg0
    mov fs, arg0

    push arg1
    lea rax, [rip + tmp]
    push rax
    retfq
    tmp:

    ltr arg2w
    ret

.global do_syscall
do_syscall:
    syscall
    ret

.global jump_to_user_mode
jump_to_user_mode:
    // #if FUNCTIONS_SYSV
    //     mov rcx, arg0
    // #endif
    mov r11, arg1
    mov rsp, arg2
    mov rax, 0x23 // user data
    mov ds, rax
    mov es, rax
    mov fs, rax
    sysretq

#define trap_frame_size 0x40
.macro save_trap_frame
    mov [rbp - 0x08], r10
    mov [rbp - 0x10], r9
    mov [rbp - 0x18], r8
    mov [rbp - 0x20], rdx
    mov [rbp - 0x28], rax
    mov [rbp - 0x30], rdi
    mov [rbp - 0x38], rsi
.endmacro

.macro restore_trap_frame
    mov r10, [rbp - 0x08]
    mov r9,  [rbp - 0x10]
    mov r8,  [rbp - 0x18]
    mov rdx, [rbp - 0x20]
    mov rax, [rbp - 0x28]
    mov rdi, [rbp - 0x30]
    mov rsi, [rbp - 0x38]
.endmacro

.extern root_syscall_handler
.global syscall_stub
syscall_stub:
    // interrupts are cleared with IA32_FMASK
    swapgs

    mov gs:[0x10], rcx
    mov gs:[0x18], r11

    mov rcx, 0x10 // kernel data
    mov ds, rcx
    mov es, rcx
    mov fs, rcx

    mov rcx, gs:[0x08] // load tss
    mov r11, rsp
    mov rsp, [rcx + 0x04] // rsp0

    push 0x20 | 3  // push user ss
    push r11       // push rsp
    push gs:[0x18] // push flags
    push 0x28 | 3  // push user cs
    push gs:[0x10] // push return rip

    push rbp
    mov rbp, rsp
    sub rsp, trap_frame_size
    save_trap_frame

    mov gs:[0x20], rbp

    cld

    #ifdef FUNCTIONS_KERNEL
        // mov arg0, rsp 
        .extern SERVICE_TABLE
        .extern SERVICE_TABLE_ARGS
        lea rcx, [SERVICE_TABLE_ARGS + rip]
        movzx rcx, byte ptr [rcx + rax]
        mov rbp, rsp

        cmp cl, 4
        jle no_stack_args

        sub cl, 4
        lea rdi, [rcx * 8 + 0x20] // allocate register homes
        sub rsp, rdi
        lea rsi, [r11 + 0x28] // caller stack (register homes + return address)
        lea rdi, [rsp + 0x20] // with register homes
        rep movsq

        no_stack_args:

        lea r11, [SERVICE_TABLE + rip]
        mov r11, [r11 + rax * 8]

        mov arg0, r10
        // rdx, r8, and r9 should be the same
        call r11

        mov rsp, rbp
    #endif

    mov rbp, gs:[0x20]

    add rsp, trap_frame_size
    restore_trap_frame
    pop rbp

    pop gs:[0x10] // pop return rip
    add rsp, 8    // pop user cs
    pop gs:[0x18] // pop flags
    pop r11       // pop stack
    pop rcx       // pop ss
    mov ds, rcx
    mov es, rcx
    mov fs, rcx

    mov rsp, r11

    mov rcx, gs:[0x10]
    mov r11, gs:[0x18]

    swapgs
    sysretq

.extern root_err_isr
.macro isr_err_stub n
.align 4
.global isr_stub_\n\()
isr_stub_\n\():

    xchg [rsp], r11
    push r10
    push r9
    push r8
    push rdx
    push rcx
    push rax
    cld

    mov arg2, r11
    mov arg0, rsp 
    mov arg1, \n\()

    cmp arg1, 0xe
    jne 0f
    bt arg2, 4 // if bit 4 set, we are instruction fetch
    jnc 0f
    mov r11, [rsp + 0x50] // caller stack
    push [r11] // if we call a null ptr, return address will be here
    jmp 1f

    0:
    push [rsp + 0x38]
    1:
    jmp root_err_isr

    pop rax
    pop rcx
    pop rdx
    pop r8
    pop r9
    pop r10
    // pop r11 ; popped by erro

    iretq
.endm

.extern root_isr
.macro isr_no_err_stub n
.align 4
.global isr_stub_\n\()
isr_stub_\n\():
    cli
    swapgs
    mov gs:[0x10], rcx
    mov gs:[0x18], r11

    mov rcx, 0x10 // kernel data
    mov ds, rcx
    mov es, rcx
    mov fs, rcx

    // mov rcx, gs:[0x08] // load tss
    // mov r11, rsp
    // mov rsp, [rcx + 0x04] // rsp0

    // push [r11 + 0x20] // push ss
    // push [r11 + 0x18] // push rsp
    // push [r11 + 0x10] // push flags
    // push [r11 + 0x08] // push cs
    // push [r11 + 0x00] // push return rip

    push rbp
    mov rbp, rsp
    sub rsp, trap_frame_size
    save_trap_frame

    //add rbp, 0x28
    mov gs:[0x20], rsp

    mov arg0, \n\()
    call root_isr

    //sub rbp, 0x28

    restore_trap_frame
    add rsp, trap_frame_size
    pop rbp

    // pop [r11 + 0x00] // pop return rip
    // pop [r11 + 0x08] // pop cs
    // pop [r11 + 0x10] // pop flags
    // pop [r11 + 0x18] // pop rsp
    // pop [r11 + 0x20] // pop ss

    // mov rsp, [r11 + 0x18]
    // sub rsp, 48 // have to sub isr items

    mov rcx, [rsp + 0x20] // ss hopefully
    mov ds, rcx
    mov es, rcx
    mov fs, rcx

    mov rcx, gs:[0x10]
    mov r11, gs:[0x18]

    swapgs
    iretq

    push r11
    push r10
    push r9
    push r8
    push rdx
    push rcx
    push rax
    cld

    mov arg0, rsp 
    mov arg1, \n\()
    call root_isr

    pop rax
    pop rcx
    pop rdx
    pop r8
    pop r9
    pop r10
    pop r11

    iretq
.endm

isr_no_err_stub 0
isr_no_err_stub 1
isr_no_err_stub 2
isr_no_err_stub 3
isr_no_err_stub 4
isr_no_err_stub 5
isr_no_err_stub 6
isr_no_err_stub 7
isr_err_stub    8
isr_no_err_stub 9
isr_err_stub    10
isr_err_stub    11
isr_err_stub    12
isr_err_stub    13
isr_err_stub    14
isr_no_err_stub 15
isr_no_err_stub 16
isr_err_stub    17
isr_no_err_stub 18
isr_no_err_stub 19
isr_no_err_stub 20
isr_no_err_stub 21
isr_no_err_stub 22
isr_no_err_stub 23
isr_no_err_stub 24
isr_no_err_stub 25
isr_no_err_stub 26
isr_no_err_stub 27
isr_no_err_stub 28
isr_no_err_stub 29
isr_err_stub    30
isr_no_err_stub 31
isr_no_err_stub 32
isr_no_err_stub 33
isr_no_err_stub 34
isr_no_err_stub 35
isr_no_err_stub 36
isr_no_err_stub 37
isr_no_err_stub 38
isr_no_err_stub 39
isr_no_err_stub 40
isr_no_err_stub 41
isr_no_err_stub 42
isr_no_err_stub 43
isr_no_err_stub 44
isr_no_err_stub 45
isr_no_err_stub 46
isr_no_err_stub 47
isr_no_err_stub 48
isr_no_err_stub 49
isr_no_err_stub 50
isr_no_err_stub 51
isr_no_err_stub 52
isr_no_err_stub 53
isr_no_err_stub 54
isr_no_err_stub 55
isr_no_err_stub 56
isr_no_err_stub 57
isr_no_err_stub 58
isr_no_err_stub 59
isr_no_err_stub 60
isr_no_err_stub 61
isr_no_err_stub 62
isr_no_err_stub 63
isr_no_err_stub 64
isr_no_err_stub 65
isr_no_err_stub 66
isr_no_err_stub 67
isr_no_err_stub 68
isr_no_err_stub 69
isr_no_err_stub 70
isr_no_err_stub 71
isr_no_err_stub 72
isr_no_err_stub 73
isr_no_err_stub 74
isr_no_err_stub 75
isr_no_err_stub 76
isr_no_err_stub 77
isr_no_err_stub 78
isr_no_err_stub 79
isr_no_err_stub 80
isr_no_err_stub 81
isr_no_err_stub 82
isr_no_err_stub 83
isr_no_err_stub 84
isr_no_err_stub 85
isr_no_err_stub 86
isr_no_err_stub 87
isr_no_err_stub 88
isr_no_err_stub 89
isr_no_err_stub 90
isr_no_err_stub 91
isr_no_err_stub 92
isr_no_err_stub 93
isr_no_err_stub 94
isr_no_err_stub 95
isr_no_err_stub 96
isr_no_err_stub 97
isr_no_err_stub 98
isr_no_err_stub 99
isr_no_err_stub 100
isr_no_err_stub 101
isr_no_err_stub 102
isr_no_err_stub 103
isr_no_err_stub 104
isr_no_err_stub 105
isr_no_err_stub 106
isr_no_err_stub 107
isr_no_err_stub 108
isr_no_err_stub 109
isr_no_err_stub 110
isr_no_err_stub 111
isr_no_err_stub 112
isr_no_err_stub 113
isr_no_err_stub 114
isr_no_err_stub 115
isr_no_err_stub 116
isr_no_err_stub 117
isr_no_err_stub 118
isr_no_err_stub 119
isr_no_err_stub 120
isr_no_err_stub 121
isr_no_err_stub 122
isr_no_err_stub 123
isr_no_err_stub 124
isr_no_err_stub 125
isr_no_err_stub 126
isr_no_err_stub 127
isr_no_err_stub 128
isr_no_err_stub 129
isr_no_err_stub 130
isr_no_err_stub 131
isr_no_err_stub 132
isr_no_err_stub 133
isr_no_err_stub 134
isr_no_err_stub 135
isr_no_err_stub 136
isr_no_err_stub 137
isr_no_err_stub 138
isr_no_err_stub 139
isr_no_err_stub 140
isr_no_err_stub 141
isr_no_err_stub 142
isr_no_err_stub 143
isr_no_err_stub 144
isr_no_err_stub 145
isr_no_err_stub 146
isr_no_err_stub 147
isr_no_err_stub 148
isr_no_err_stub 149
isr_no_err_stub 150
isr_no_err_stub 151
isr_no_err_stub 152
isr_no_err_stub 153
isr_no_err_stub 154
isr_no_err_stub 155
isr_no_err_stub 156
isr_no_err_stub 157
isr_no_err_stub 158
isr_no_err_stub 159
isr_no_err_stub 160
isr_no_err_stub 161
isr_no_err_stub 162
isr_no_err_stub 163
isr_no_err_stub 164
isr_no_err_stub 165
isr_no_err_stub 166
isr_no_err_stub 167
isr_no_err_stub 168
isr_no_err_stub 169
isr_no_err_stub 170
isr_no_err_stub 171
isr_no_err_stub 172
isr_no_err_stub 173
isr_no_err_stub 174
isr_no_err_stub 175
isr_no_err_stub 176
isr_no_err_stub 177
isr_no_err_stub 178
isr_no_err_stub 179
isr_no_err_stub 180
isr_no_err_stub 181
isr_no_err_stub 182
isr_no_err_stub 183
isr_no_err_stub 184
isr_no_err_stub 185
isr_no_err_stub 186
isr_no_err_stub 187
isr_no_err_stub 188
isr_no_err_stub 189
isr_no_err_stub 190
isr_no_err_stub 191
isr_no_err_stub 192
isr_no_err_stub 193
isr_no_err_stub 194
isr_no_err_stub 195
isr_no_err_stub 196
isr_no_err_stub 197
isr_no_err_stub 198
isr_no_err_stub 199
isr_no_err_stub 200
isr_no_err_stub 201
isr_no_err_stub 202
isr_no_err_stub 203
isr_no_err_stub 204
isr_no_err_stub 205
isr_no_err_stub 206
isr_no_err_stub 207
isr_no_err_stub 208
isr_no_err_stub 209
isr_no_err_stub 210
isr_no_err_stub 211
isr_no_err_stub 212
isr_no_err_stub 213
isr_no_err_stub 214
isr_no_err_stub 215
isr_no_err_stub 216
isr_no_err_stub 217
isr_no_err_stub 218
isr_no_err_stub 219
isr_no_err_stub 220
isr_no_err_stub 221
isr_no_err_stub 222
isr_no_err_stub 223
isr_no_err_stub 224
isr_no_err_stub 225
isr_no_err_stub 226
isr_no_err_stub 227
isr_no_err_stub 228
isr_no_err_stub 229
isr_no_err_stub 230
isr_no_err_stub 231
isr_no_err_stub 232
isr_no_err_stub 233
isr_no_err_stub 234
isr_no_err_stub 235
isr_no_err_stub 236
isr_no_err_stub 237
isr_no_err_stub 238
isr_no_err_stub 239
isr_no_err_stub 240
isr_no_err_stub 241
isr_no_err_stub 242
isr_no_err_stub 243
isr_no_err_stub 244
isr_no_err_stub 245
isr_no_err_stub 246
isr_no_err_stub 247
isr_no_err_stub 248
isr_no_err_stub 249
isr_no_err_stub 250
isr_no_err_stub 251
isr_no_err_stub 252
isr_no_err_stub 253
isr_no_err_stub 254
isr_no_err_stub 255

.section .drectve
.asciz " -export:syscall_stub"
.asciz " -export:isr_stub_32"