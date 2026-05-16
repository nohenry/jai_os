
Msr :: enum u32 {
    IA32_EFER           :: 0xc000_0080;
    IA32_STAR           :: 0xc000_0081;
    IA32_LSTAR          :: 0xc000_0082;
    IA32_FMASK          :: 0xc000_0084;
    IA32_GS_BASE        :: 0xc000_0101;
    IA32_KERNEL_GS_BASE :: 0xc000_0102;
}

call_kernel_main :: (fn: *void, kernel_parameters: *void, rsp: u64) #c_call #foreign functions;
read_cr3 :: () -> u64 #c_call #foreign functions;
write_cr3 :: (cr3: u64) #c_call #foreign functions;
read_rip :: () -> u64 #c_call #foreign functions;
read_rsp :: () -> u64 #c_call #foreign functions;

read_msr :: inline (register: Msr) -> u64 { return read_msr(cast(u64)register); }
write_msr :: inline (register: Msr, value: u64) { write_msr(cast(u64)register, value); }
read_msr :: (register: u64) -> u64 #c_call #foreign functions;
write_msr :: (register: u64, value: u64) #c_call #foreign functions;

flush_page :: (virtual_address: u64) #c_call #foreign functions;

read_gs :: () -> u64 #c_call #foreign functions;
load_idt :: (gdt_pointer: *void) #c_call #foreign functions;
load_gdt :: (gdt_pointer: *void) #c_call #foreign functions;
load_selectors :: (data_selector: u64, code_selector: u64, tss_selector: u64) #c_call #foreign functions;

default_context: #Context;

#scope_file
#load "paging.jai";
#load "descriptor.jai";
#load "serial.jai";
// #load "acpi.jai";
// #load "pci.jai";
#load "apic.jai";
functions :: #library,no_dll "../../.build/functions";
#scope_export

jump_to_user_mode :: (rip: *void, flags: u64, rsp: u64) #c_call #foreign functions;
syscall_stub :: () #c_call #foreign functions;
do_syscall :: () #c_call #foreign functions;

isr_stub_0 :: () #c_call #foreign functions;
isr_stub_1 :: () #c_call #foreign functions;
isr_stub_2 :: () #c_call #foreign functions;
isr_stub_3 :: () #c_call #foreign functions;
isr_stub_4 :: () #c_call #foreign functions;
isr_stub_5 :: () #c_call #foreign functions;
isr_stub_6 :: () #c_call #foreign functions;
isr_stub_7 :: () #c_call #foreign functions;
isr_stub_8 :: () #c_call #foreign functions;
isr_stub_9 :: () #c_call #foreign functions;
isr_stub_10 :: () #c_call #foreign functions;
isr_stub_11 :: () #c_call #foreign functions;
isr_stub_12 :: () #c_call #foreign functions;
isr_stub_13 :: () #c_call #foreign functions;
isr_stub_14 :: () #c_call #foreign functions;
isr_stub_15 :: () #c_call #foreign functions;
isr_stub_16 :: () #c_call #foreign functions;
isr_stub_17 :: () #c_call #foreign functions;
isr_stub_18 :: () #c_call #foreign functions;
isr_stub_19 :: () #c_call #foreign functions;
isr_stub_20 :: () #c_call #foreign functions;
isr_stub_21 :: () #c_call #foreign functions;
isr_stub_22 :: () #c_call #foreign functions;
isr_stub_23 :: () #c_call #foreign functions;
isr_stub_24 :: () #c_call #foreign functions;
isr_stub_25 :: () #c_call #foreign functions;
isr_stub_26 :: () #c_call #foreign functions;
isr_stub_27 :: () #c_call #foreign functions;
isr_stub_28 :: () #c_call #foreign functions;
isr_stub_29 :: () #c_call #foreign functions;
isr_stub_30 :: () #c_call #foreign functions;
isr_stub_31 :: () #c_call #foreign functions;
isr_stub_32 :: () #c_call #foreign functions;
isr_stub_33 :: () #c_call #foreign functions;
isr_stub_34 :: () #c_call #foreign functions;
isr_stub_35 :: () #c_call #foreign functions;
isr_stub_36 :: () #c_call #foreign functions;
isr_stub_37 :: () #c_call #foreign functions;
isr_stub_38 :: () #c_call #foreign functions;
isr_stub_39 :: () #c_call #foreign functions;
isr_stub_40 :: () #c_call #foreign functions;
isr_stub_41 :: () #c_call #foreign functions;
isr_stub_42 :: () #c_call #foreign functions;
isr_stub_43 :: () #c_call #foreign functions;
isr_stub_44 :: () #c_call #foreign functions;
isr_stub_45 :: () #c_call #foreign functions;
isr_stub_46 :: () #c_call #foreign functions;
isr_stub_47 :: () #c_call #foreign functions;
isr_stub_48 :: () #c_call #foreign functions;
isr_stub_49 :: () #c_call #foreign functions;
isr_stub_50 :: () #c_call #foreign functions;
isr_stub_51 :: () #c_call #foreign functions;
isr_stub_52 :: () #c_call #foreign functions;
isr_stub_53 :: () #c_call #foreign functions;
isr_stub_54 :: () #c_call #foreign functions;
isr_stub_55 :: () #c_call #foreign functions;
isr_stub_56 :: () #c_call #foreign functions;
isr_stub_57 :: () #c_call #foreign functions;
isr_stub_58 :: () #c_call #foreign functions;
isr_stub_59 :: () #c_call #foreign functions;
isr_stub_60 :: () #c_call #foreign functions;
isr_stub_61 :: () #c_call #foreign functions;
isr_stub_62 :: () #c_call #foreign functions;
isr_stub_63 :: () #c_call #foreign functions;
isr_stub_64 :: () #c_call #foreign functions;
isr_stub_65 :: () #c_call #foreign functions;
isr_stub_66 :: () #c_call #foreign functions;
isr_stub_67 :: () #c_call #foreign functions;
isr_stub_68 :: () #c_call #foreign functions;
isr_stub_69 :: () #c_call #foreign functions;
isr_stub_70 :: () #c_call #foreign functions;
isr_stub_71 :: () #c_call #foreign functions;
isr_stub_72 :: () #c_call #foreign functions;
isr_stub_73 :: () #c_call #foreign functions;
isr_stub_74 :: () #c_call #foreign functions;
isr_stub_75 :: () #c_call #foreign functions;
isr_stub_76 :: () #c_call #foreign functions;
isr_stub_77 :: () #c_call #foreign functions;
isr_stub_78 :: () #c_call #foreign functions;
isr_stub_79 :: () #c_call #foreign functions;
isr_stub_80 :: () #c_call #foreign functions;
isr_stub_81 :: () #c_call #foreign functions;
isr_stub_82 :: () #c_call #foreign functions;
isr_stub_83 :: () #c_call #foreign functions;
isr_stub_84 :: () #c_call #foreign functions;
isr_stub_85 :: () #c_call #foreign functions;
isr_stub_86 :: () #c_call #foreign functions;
isr_stub_87 :: () #c_call #foreign functions;
isr_stub_88 :: () #c_call #foreign functions;
isr_stub_89 :: () #c_call #foreign functions;
isr_stub_90 :: () #c_call #foreign functions;
isr_stub_91 :: () #c_call #foreign functions;
isr_stub_92 :: () #c_call #foreign functions;
isr_stub_93 :: () #c_call #foreign functions;
isr_stub_94 :: () #c_call #foreign functions;
isr_stub_95 :: () #c_call #foreign functions;
isr_stub_96 :: () #c_call #foreign functions;
isr_stub_97 :: () #c_call #foreign functions;
isr_stub_98 :: () #c_call #foreign functions;
isr_stub_99 :: () #c_call #foreign functions;
isr_stub_100 :: () #c_call #foreign functions;
isr_stub_101 :: () #c_call #foreign functions;
isr_stub_102 :: () #c_call #foreign functions;
isr_stub_103 :: () #c_call #foreign functions;
isr_stub_104 :: () #c_call #foreign functions;
isr_stub_105 :: () #c_call #foreign functions;
isr_stub_106 :: () #c_call #foreign functions;
isr_stub_107 :: () #c_call #foreign functions;
isr_stub_108 :: () #c_call #foreign functions;
isr_stub_109 :: () #c_call #foreign functions;
isr_stub_110 :: () #c_call #foreign functions;
isr_stub_111 :: () #c_call #foreign functions;
isr_stub_112 :: () #c_call #foreign functions;
isr_stub_113 :: () #c_call #foreign functions;
isr_stub_114 :: () #c_call #foreign functions;
isr_stub_115 :: () #c_call #foreign functions;
isr_stub_116 :: () #c_call #foreign functions;
isr_stub_117 :: () #c_call #foreign functions;
isr_stub_118 :: () #c_call #foreign functions;
isr_stub_119 :: () #c_call #foreign functions;
isr_stub_120 :: () #c_call #foreign functions;
isr_stub_121 :: () #c_call #foreign functions;
isr_stub_122 :: () #c_call #foreign functions;
isr_stub_123 :: () #c_call #foreign functions;
isr_stub_124 :: () #c_call #foreign functions;
isr_stub_125 :: () #c_call #foreign functions;
isr_stub_126 :: () #c_call #foreign functions;
isr_stub_127 :: () #c_call #foreign functions;
isr_stub_128 :: () #c_call #foreign functions;
isr_stub_129 :: () #c_call #foreign functions;
isr_stub_130 :: () #c_call #foreign functions;
isr_stub_131 :: () #c_call #foreign functions;
isr_stub_132 :: () #c_call #foreign functions;
isr_stub_133 :: () #c_call #foreign functions;
isr_stub_134 :: () #c_call #foreign functions;
isr_stub_135 :: () #c_call #foreign functions;
isr_stub_136 :: () #c_call #foreign functions;
isr_stub_137 :: () #c_call #foreign functions;
isr_stub_138 :: () #c_call #foreign functions;
isr_stub_139 :: () #c_call #foreign functions;
isr_stub_140 :: () #c_call #foreign functions;
isr_stub_141 :: () #c_call #foreign functions;
isr_stub_142 :: () #c_call #foreign functions;
isr_stub_143 :: () #c_call #foreign functions;
isr_stub_144 :: () #c_call #foreign functions;
isr_stub_145 :: () #c_call #foreign functions;
isr_stub_146 :: () #c_call #foreign functions;
isr_stub_147 :: () #c_call #foreign functions;
isr_stub_148 :: () #c_call #foreign functions;
isr_stub_149 :: () #c_call #foreign functions;
isr_stub_150 :: () #c_call #foreign functions;
isr_stub_151 :: () #c_call #foreign functions;
isr_stub_152 :: () #c_call #foreign functions;
isr_stub_153 :: () #c_call #foreign functions;
isr_stub_154 :: () #c_call #foreign functions;
isr_stub_155 :: () #c_call #foreign functions;
isr_stub_156 :: () #c_call #foreign functions;
isr_stub_157 :: () #c_call #foreign functions;
isr_stub_158 :: () #c_call #foreign functions;
isr_stub_159 :: () #c_call #foreign functions;
isr_stub_160 :: () #c_call #foreign functions;
isr_stub_161 :: () #c_call #foreign functions;
isr_stub_162 :: () #c_call #foreign functions;
isr_stub_163 :: () #c_call #foreign functions;
isr_stub_164 :: () #c_call #foreign functions;
isr_stub_165 :: () #c_call #foreign functions;
isr_stub_166 :: () #c_call #foreign functions;
isr_stub_167 :: () #c_call #foreign functions;
isr_stub_168 :: () #c_call #foreign functions;
isr_stub_169 :: () #c_call #foreign functions;
isr_stub_170 :: () #c_call #foreign functions;
isr_stub_171 :: () #c_call #foreign functions;
isr_stub_172 :: () #c_call #foreign functions;
isr_stub_173 :: () #c_call #foreign functions;
isr_stub_174 :: () #c_call #foreign functions;
isr_stub_175 :: () #c_call #foreign functions;
isr_stub_176 :: () #c_call #foreign functions;
isr_stub_177 :: () #c_call #foreign functions;
isr_stub_178 :: () #c_call #foreign functions;
isr_stub_179 :: () #c_call #foreign functions;
isr_stub_180 :: () #c_call #foreign functions;
isr_stub_181 :: () #c_call #foreign functions;
isr_stub_182 :: () #c_call #foreign functions;
isr_stub_183 :: () #c_call #foreign functions;
isr_stub_184 :: () #c_call #foreign functions;
isr_stub_185 :: () #c_call #foreign functions;
isr_stub_186 :: () #c_call #foreign functions;
isr_stub_187 :: () #c_call #foreign functions;
isr_stub_188 :: () #c_call #foreign functions;
isr_stub_189 :: () #c_call #foreign functions;
isr_stub_190 :: () #c_call #foreign functions;
isr_stub_191 :: () #c_call #foreign functions;
isr_stub_192 :: () #c_call #foreign functions;
isr_stub_193 :: () #c_call #foreign functions;
isr_stub_194 :: () #c_call #foreign functions;
isr_stub_195 :: () #c_call #foreign functions;
isr_stub_196 :: () #c_call #foreign functions;
isr_stub_197 :: () #c_call #foreign functions;
isr_stub_198 :: () #c_call #foreign functions;
isr_stub_199 :: () #c_call #foreign functions;
isr_stub_200 :: () #c_call #foreign functions;
isr_stub_201 :: () #c_call #foreign functions;
isr_stub_202 :: () #c_call #foreign functions;
isr_stub_203 :: () #c_call #foreign functions;
isr_stub_204 :: () #c_call #foreign functions;
isr_stub_205 :: () #c_call #foreign functions;
isr_stub_206 :: () #c_call #foreign functions;
isr_stub_207 :: () #c_call #foreign functions;
isr_stub_208 :: () #c_call #foreign functions;
isr_stub_209 :: () #c_call #foreign functions;
isr_stub_210 :: () #c_call #foreign functions;
isr_stub_211 :: () #c_call #foreign functions;
isr_stub_212 :: () #c_call #foreign functions;
isr_stub_213 :: () #c_call #foreign functions;
isr_stub_214 :: () #c_call #foreign functions;
isr_stub_215 :: () #c_call #foreign functions;
isr_stub_216 :: () #c_call #foreign functions;
isr_stub_217 :: () #c_call #foreign functions;
isr_stub_218 :: () #c_call #foreign functions;
isr_stub_219 :: () #c_call #foreign functions;
isr_stub_220 :: () #c_call #foreign functions;
isr_stub_221 :: () #c_call #foreign functions;
isr_stub_222 :: () #c_call #foreign functions;
isr_stub_223 :: () #c_call #foreign functions;
isr_stub_224 :: () #c_call #foreign functions;
isr_stub_225 :: () #c_call #foreign functions;
isr_stub_226 :: () #c_call #foreign functions;
isr_stub_227 :: () #c_call #foreign functions;
isr_stub_228 :: () #c_call #foreign functions;
isr_stub_229 :: () #c_call #foreign functions;
isr_stub_230 :: () #c_call #foreign functions;
isr_stub_231 :: () #c_call #foreign functions;
isr_stub_232 :: () #c_call #foreign functions;
isr_stub_233 :: () #c_call #foreign functions;
isr_stub_234 :: () #c_call #foreign functions;
isr_stub_235 :: () #c_call #foreign functions;
isr_stub_236 :: () #c_call #foreign functions;
isr_stub_237 :: () #c_call #foreign functions;
isr_stub_238 :: () #c_call #foreign functions;
isr_stub_239 :: () #c_call #foreign functions;
isr_stub_240 :: () #c_call #foreign functions;
isr_stub_241 :: () #c_call #foreign functions;
isr_stub_242 :: () #c_call #foreign functions;
isr_stub_243 :: () #c_call #foreign functions;
isr_stub_244 :: () #c_call #foreign functions;
isr_stub_245 :: () #c_call #foreign functions;
isr_stub_246 :: () #c_call #foreign functions;
isr_stub_247 :: () #c_call #foreign functions;
isr_stub_248 :: () #c_call #foreign functions;
isr_stub_249 :: () #c_call #foreign functions;
isr_stub_250 :: () #c_call #foreign functions;
isr_stub_251 :: () #c_call #foreign functions;
isr_stub_252 :: () #c_call #foreign functions;
isr_stub_253 :: () #c_call #foreign functions;
isr_stub_254 :: () #c_call #foreign functions;
isr_stub_255 :: () #c_call #foreign functions;

isr_stubs :: () #c_call .[
    isr_stub_0,
    isr_stub_1,
    isr_stub_2,
    isr_stub_3,
    isr_stub_4,
    isr_stub_5,
    isr_stub_6,
    isr_stub_7,
    isr_stub_8,
    isr_stub_9,
    isr_stub_10,
    isr_stub_11,
    isr_stub_12,
    isr_stub_13,
    isr_stub_14,
    isr_stub_15,
    isr_stub_16,
    isr_stub_17,
    isr_stub_18,
    isr_stub_19,
    isr_stub_20,
    isr_stub_21,
    isr_stub_22,
    isr_stub_23,
    isr_stub_24,
    isr_stub_25,
    isr_stub_26,
    isr_stub_27,
    isr_stub_28,
    isr_stub_29,
    isr_stub_30,
    isr_stub_31,
    isr_stub_32, 
    isr_stub_33, 
    isr_stub_34, 
    isr_stub_35, 
    isr_stub_36, 
    isr_stub_37, 
    isr_stub_38, 
    isr_stub_39, 
    isr_stub_40, 
    isr_stub_41, 
    isr_stub_42, 
    isr_stub_43, 
    isr_stub_44, 
    isr_stub_45, 
    isr_stub_46, 
    isr_stub_47, 
    isr_stub_48, 
    isr_stub_49, 
    isr_stub_50, 
    isr_stub_51, 
    isr_stub_52, 
    isr_stub_53, 
    isr_stub_54, 
    isr_stub_55, 
    isr_stub_56, 
    isr_stub_57, 
    isr_stub_58, 
    isr_stub_59, 
    isr_stub_60, 
    isr_stub_61, 
    isr_stub_62, 
    isr_stub_63, 
    isr_stub_64, 
    isr_stub_65, 
    isr_stub_66, 
    isr_stub_67, 
    isr_stub_68, 
    isr_stub_69, 
    isr_stub_70, 
    isr_stub_71, 
    isr_stub_72, 
    isr_stub_73, 
    isr_stub_74, 
    isr_stub_75, 
    isr_stub_76, 
    isr_stub_77, 
    isr_stub_78, 
    isr_stub_79, 
    isr_stub_80, 
    isr_stub_81, 
    isr_stub_82, 
    isr_stub_83, 
    isr_stub_84, 
    isr_stub_85, 
    isr_stub_86, 
    isr_stub_87, 
    isr_stub_88, 
    isr_stub_89, 
    isr_stub_90, 
    isr_stub_91, 
    isr_stub_92, 
    isr_stub_93, 
    isr_stub_94, 
    isr_stub_95, 
    isr_stub_96, 
    isr_stub_97, 
    isr_stub_98, 
    isr_stub_99, 
    isr_stub_100, 
    isr_stub_101, 
    isr_stub_102, 
    isr_stub_103, 
    isr_stub_104, 
    isr_stub_105, 
    isr_stub_106, 
    isr_stub_107, 
    isr_stub_108, 
    isr_stub_109, 
    isr_stub_110, 
    isr_stub_111, 
    isr_stub_112, 
    isr_stub_113, 
    isr_stub_114, 
    isr_stub_115, 
    isr_stub_116, 
    isr_stub_117, 
    isr_stub_118, 
    isr_stub_119, 
    isr_stub_120, 
    isr_stub_121, 
    isr_stub_122, 
    isr_stub_123, 
    isr_stub_124, 
    isr_stub_125, 
    isr_stub_126, 
    isr_stub_127, 
    isr_stub_128, 
    isr_stub_129, 
    isr_stub_130, 
    isr_stub_131, 
    isr_stub_132, 
    isr_stub_133, 
    isr_stub_134, 
    isr_stub_135, 
    isr_stub_136, 
    isr_stub_137, 
    isr_stub_138, 
    isr_stub_139, 
    isr_stub_140, 
    isr_stub_141, 
    isr_stub_142, 
    isr_stub_143, 
    isr_stub_144, 
    isr_stub_145, 
    isr_stub_146, 
    isr_stub_147, 
    isr_stub_148, 
    isr_stub_149, 
    isr_stub_150, 
    isr_stub_151, 
    isr_stub_152, 
    isr_stub_153, 
    isr_stub_154, 
    isr_stub_155, 
    isr_stub_156, 
    isr_stub_157, 
    isr_stub_158, 
    isr_stub_159, 
    isr_stub_160, 
    isr_stub_161, 
    isr_stub_162, 
    isr_stub_163, 
    isr_stub_164, 
    isr_stub_165, 
    isr_stub_166, 
    isr_stub_167, 
    isr_stub_168, 
    isr_stub_169, 
    isr_stub_170, 
    isr_stub_171, 
    isr_stub_172, 
    isr_stub_173, 
    isr_stub_174, 
    isr_stub_175, 
    isr_stub_176, 
    isr_stub_177, 
    isr_stub_178, 
    isr_stub_179, 
    isr_stub_180, 
    isr_stub_181, 
    isr_stub_182, 
    isr_stub_183, 
    isr_stub_184, 
    isr_stub_185, 
    isr_stub_186, 
    isr_stub_187, 
    isr_stub_188, 
    isr_stub_189, 
    isr_stub_190, 
    isr_stub_191, 
    isr_stub_192, 
    isr_stub_193, 
    isr_stub_194, 
    isr_stub_195, 
    isr_stub_196, 
    isr_stub_197, 
    isr_stub_198, 
    isr_stub_199, 
    isr_stub_200, 
    isr_stub_201, 
    isr_stub_202, 
    isr_stub_203, 
    isr_stub_204, 
    isr_stub_205, 
    isr_stub_206, 
    isr_stub_207, 
    isr_stub_208, 
    isr_stub_209, 
    isr_stub_210, 
    isr_stub_211, 
    isr_stub_212, 
    isr_stub_213, 
    isr_stub_214, 
    isr_stub_215, 
    isr_stub_216, 
    isr_stub_217, 
    isr_stub_218, 
    isr_stub_219, 
    isr_stub_220, 
    isr_stub_221, 
    isr_stub_222, 
    isr_stub_223, 
    isr_stub_224, 
    isr_stub_225, 
    isr_stub_226, 
    isr_stub_227, 
    isr_stub_228, 
    isr_stub_229, 
    isr_stub_230, 
    isr_stub_231, 
    isr_stub_232, 
    isr_stub_233, 
    isr_stub_234, 
    isr_stub_235, 
    isr_stub_236, 
    isr_stub_237, 
    isr_stub_238, 
    isr_stub_239, 
    isr_stub_240, 
    isr_stub_241, 
    isr_stub_242, 
    isr_stub_243, 
    isr_stub_244, 
    isr_stub_245, 
    isr_stub_246, 
    isr_stub_247, 
    isr_stub_248, 
    isr_stub_249, 
    isr_stub_250, 
    isr_stub_251, 
    isr_stub_252, 
    isr_stub_253, 
    isr_stub_254, 
    isr_stub_255, 
];


