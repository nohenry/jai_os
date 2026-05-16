programs :: #import,file "programs/build.jai";

build_api :: (path: string) {
    w := compiler_create_workspace(tprint("API %", basename(path)));

    options := get_build_options(w);

    set_working_directory(#filepath);

    options.os_target = .WINDOWS;
    options.output_executable_name = basename(path);
    // options.use_custom_link_command = true;
    options.backend   = .LLVM;
    options.llvm_options.output_llvm_ir = true;
    options.import_path = .["C:/bin/jai_for_os/modules/", "modules_none", "modules"];
    options.output_type = .DYNAMIC_LIBRARY;
    options.dead_code_elimination = .ALL;
    set_build_options(options, w);

    compiler_begin_intercept(w);
    add_build_file(path, w);

    message_loop_api(w);
    compiler_end_intercept(w);
}

build_asm :: (name: string, source: string) -> dll_path:string {
    options := get_build_options();
    input_path := tprint("%/%.S", options.intermediate_path, name);
    output_path := tprint("%/%.dll", options.intermediate_path, name);
    write_entire_file(input_path, source);

    args: [..]string;
    array_add(*args, "clang");
    array_add(*args, "-masm=intel");
    array_add(*args, "-shared", "-g");
    // array_add(*args, "-DFUNCTIONS_WIN64");
    array_add(*args, input_path);
    array_add(*args, "-nostdlib");
    array_add(*args, "-o", output_path);

    run_command(..args);

    return output_path;
}

message_loop_api :: (w: Workspace) {
    while true {
        message := compiler_wait_for_message();
        if message.kind == {
            case .COMPLETE;  break;
            case .FAILED_IMPORT;
                m := cast(*Message_Failed_Import)message;
                if m.target_module_name == "Service_Routines_List" {
                    sb: String_Builder;
                    #import "Service_Routines";
                    sv := get_service_routines();


                    print_to_builder(*sb, #string DONE

syscall :: ($n: u32) #expand {
    #bytes .[
        0xba, cast(u8)((n >> 0) & 0xFF), cast(u8)((n >> 8) & 0xFF), cast(u8)((n >> 16) & 0xFF), cast(u8)((n >> 24) & 0xFF), // mov rdx, 0
        0x0f, 0x05, // syscall
    ];
}
                    DONE);
                    // print_to_builder(*sb, "SERVICE_ROUTINES :: Service_Routine.[\n");
                    for sv {
                        // print_to_builder(*sb, ".{ \"%\", %, % },\n", it.name, it.service_index, it.arg_count);

                        print_to_builder(*sb, "#program_export Nt% :: () #c_call { syscall(%); }\n", it.name, it.service_index);
                    }
                    // print_to_builder(*sb, "];\n");
                    // print_to_builder(*sb, "#import \"Service_Routines\";");

                    // for service_routines {
                    // }

                    provide_import(message.workspace, m, .FULL_TEXT, builder_to_string(*sb));
                }
            case .PHASE;
                mp := cast(*Message_Phase) message;

                phase_message := cast(*Message_Phase) message;
                if phase_message.phase == .READY_FOR_CUSTOM_LINK_COMMAND {
                    mp.executable_name = run_api_link_command(message.workspace, phase_message);
                }
        }
    }
}


run_api_link_command :: (w: Workspace, m: *Message_Phase) -> string {
    options := get_build_options(w);
    output_filename := tprint("%/%", ifx options.output_path else ".", options.output_executable_name);

    args: [..] string;
    array_add(*args, "lld-link.exe");

    array_add(*args, "-subsystem:native");
    array_add(*args, "-debug");
    array_add(*args, "-dll", "-nodefaultlib");
    // array_add(*args, "-entry:main");

    for m.compiler_generated_object_files array_add(*args, it);
    for m.user_libraries {
        lib := it;
        extension := path_extension(lib);
        if extension == "" {
            lib = tprint("%.a", lib);
        }
        array_add(*args, lib);
    }

    array_add(*args, tprint("-out:%", output_filename));

    print("%\n", args);
    result := run_command(..args);
    if result.exit_code != 0 {
        details: string;
        if result.type == {
            case .FAILED_TO_LAUNCH;
                details = "Could not launch linker.";
            case .SIGNALED;
                details = tprint("Linker caught signal %.", result.signal);
            case;
                details = tprint("Linker exit code %.", result.exit_code);
        }
        log_error("Error: Link step failed! %", details);
        compiler_set_workspace_status(.FAILED, w);
    }

    compiler_custom_link_command_is_complete(w);
    return output_filename;
}

#run {
    options := get_build_options();
    make_directory_if_it_does_not_exist(options.intermediate_path);
    {
        args: [..]string;
        array_add(*args, "clang");
        array_add(*args, "-masm=intel");
        array_add(*args, "-c", "-g", "-gcodeview", "-mcmodel=large");
        // array_add(*args, "-DFUNCTIONS_WIN64");
        array_add(*args, "-DFUNCTIONS_KERNEL");
        array_add(*args, "modules/X86/functions.S");
        array_add(*args, "-o", tprint("%/functions.lib", options.intermediate_path));

        print("%\n", args);
        run_command(..args);

        // args.count = 0;
        // array_add(*args, "clang");
        // array_add(*args, "-masm=intel");
        // array_add(*args, "-c", "-g", "-mcmodel=large");
        // array_add(*args, "-DFUNCTIONS_KERNEL");
        // array_add(*args, "modules/X86/functions.S");
        // array_add(*args, "--target=x86_64-unknown-elf");
        // array_add(*args, "-o", tprint("%/functions.a", options.intermediate_path));

        // print("%\n", args);
        // run_command(..args);
    }

    services_path: string;
    {
        sb: String_Builder;
        init_string_builder(*sb);
        sv := get_service_routines();

        print_to_builder(*sb, ".global _DllMainCRTStartup\n_DllMainCRTStartup:\nret\n");

        for sv {
            print_to_builder(*sb, #string DONE
.global Nt%
Nt%:
    mov r10, rcx
    mov eax, %
    syscall
    ret
DONE, it.name, it.name, it.service_index);
        }
        print_to_builder(*sb, ".section .drectve\n");

        for sv {
            print_to_builder(*sb, ".asciz \" -export:Nt%\"\n", it.name);
        }

        services_path = build_asm("services", builder_to_string(*sb));
    }

    services_lib := tprint("%.lib", path_strip_extension(services_path));
    program_files := programs.build(services_lib);

    // build_api("kernel/api/services.jai");

    kernel_image_path: string;
    {
    #if false {
        w := compiler_create_workspace("Kernel");

        options := get_build_options(w);

        set_working_directory(#filepath);

        options.output_executable_name = "kernel.elf";
        options.os_target = .LINUX;
        options.use_custom_link_command = true;
        options.import_path = .["C:/bin/jai_for_os/modules/", "modules_kernel", "modules"];
        options.backend   = .X64;

        set_build_options(options, w);

        compiler_begin_intercept(w);
        add_build_file("kernel/main.jai", w);

        kernel_image_path = message_loop_elf(w);

        compiler_end_intercept(w);
        options = get_build_options(w);
    } else {
        w := compiler_create_workspace("Kernel");

        options := get_build_options(w);
        set_optimization(*options, .VERY_OPTIMIZED);

        set_working_directory(#filepath);

        options.output_executable_name = "kernel.exe";
        options.os_target = .WINDOWS;
        options.use_custom_link_command = true;
        options.import_path = .["C:/bin/jai_for_os/modules/", "modules_kernel", "modules"];
        options.backend   = .LLVM;

        set_build_options(options, w);

        compiler_begin_intercept(w);
        add_build_file("kernel/main.jai", w);

        kernel_image_path = message_loop_elf(w);

        compiler_end_intercept(w);
        options = get_build_options(w);
    }
    }


    {
        w := compiler_create_workspace("Bootloader");

        options := get_build_options(w);

        set_working_directory(#filepath);

        options.output_executable_name = "bootloader";
        options.os_target = .WINDOWS;
        options.use_custom_link_command = true;
        options.backend   = .X64;
        options.llvm_options.output_llvm_ir = true;
        options.import_path = .["C:/bin/jai_for_os/modules/", "modules_uefi", "modules"];
        // options.runtime_support_definitions = .OMIT;
        set_build_options(options, w);

        compiler_begin_intercept(w);
        add_build_file("boot/main.jai", w);

        message_loop_boot(w);
        compiler_end_intercept(w);
    }

    set_build_options_dc(.{do_output=false});


    boot_fs :: #import "Boot_Fs";
    files: [..]boot_fs.Input_File;

    kernel_image := read_entire_file(kernel_image_path);
    simple_exe := read_entire_file("programs/simple_exe/simple_exe.exe");
    services_dll := read_entire_file(services_path);
    cursor := read_entire_file("resources/sus_cursor.bmp1");
    array_add(*files,
        .{
            name = "kernel", data = .{ kernel_image.count, kernel_image.data }
        },
        .{
            name = "services.dll", data = .{ services_dll.count, services_dll.data }
        },
        .{
            name = "sus_cursor.bmp", data = .{ cursor.count, cursor.data }
        },
    );
    array_add(*files, ..program_files);
    boot_img_data := boot_fs.create_boot_image(files);
    write_entire_file("bootimg.bin", boot_img_data.data, boot_img_data.count);
    {
        print("bootimg.bin:\n");
        for_expansion :: boot_fs.for_expansion;
        boot_img := boot_fs.Boot_Image.{ boot_img_data };
        for boot_img {
            print(" - % : % bytes\n", it.name, it.data.count);
        }
    }

    result := run_command("./disk_image_generator/target/debug/disk_image_generator.exe");

    if result.exit_code != 0 {
        details: string;
        if result.type == {
            case .FAILED_TO_LAUNCH;
                details = "Could not launch iso disk creater";
            case .SIGNALED;
                details = tprint("Linker caught signal %.", result.signal);
            case;
                details = tprint("Linker exit code %.", result.exit_code);
        }
        log_error("Error: ISO creation failed %", details);
        // compiler_set_workspace_status(.FAILED, w);
    }


}



message_loop_elf :: (w: Workspace) -> string {
    exe_name: string;
    while true {
        message := compiler_wait_for_message();
        if message.kind == {
            case .COMPLETE;  break;
            case .FAILED_IMPORT;
                m := cast(*Message_Failed_Import) message;
                if m.target_module_name == "Get_Os" {
                    provide_import(message.workspace, m, .FULL_TEXT, "get_os :: () -> Operating_Sytem_Tag { return .KERNEL; }");
                }

                if m.target_module_name == "Service_Table" {
                    sb: String_Builder;
                    #import "Service_Routines";
                    sv := get_service_routines();


                    print_to_builder(*sb, "#import \"Kernel\";\n");
                    print_to_builder(*sb, "#import \"X86\";\n");
                    count := 0;
                    for sv {
                        count += 1;
                        // print_to_builder(*sb, ".{ \"%\", %, % },\n", it.name, it.service_index, it.arg_count);

                        print_to_builder(*sb, "_Nt% :: (", it.name);
                        i := 0;
                        while i < it.arg_count {
                            defer i += 1;
                            if i print_to_builder(*sb, ",");
                            print_to_builder(*sb, "arg%: *void", i);
                        }
                        print_to_builder(*sb, ") #c_call { push_context default_context { Nt%(", it.name);
                        i = 0;
                        while i < it.arg_count {
                            defer i += 1;
                            if i print_to_builder(*sb, ",");
                            print_to_builder(*sb, "xx arg%", i);
                        }
                        print_to_builder(*sb, "); } }\n");
                    }
                    print_to_builder(*sb, "#program_export SERVICE_TABLE: [%]*void;\n", count + 1);
                    print_to_builder(*sb, "#program_export SERVICE_TABLE_ARGS: [%]u8;\n", count + 1);

                    print_to_builder(*sb, "init_service_table :: () {\n");

                    for sv {
                        print_to_builder(*sb, "SERVICE_TABLE[%] = cast(*void)_Nt%;\n", it.service_index, it.name);
                        print_to_builder(*sb, "SERVICE_TABLE_ARGS[%] = %;\n", it.service_index, it.arg_count);
                    }
                    print_to_builder(*sb, "}\n");

                    provide_import(message.workspace, m, .FULL_TEXT, builder_to_string(*sb));
                }
            case .TYPECHECKED;
                mp := cast(*Message_Typechecked) message;
                for mp.procedure_bodies {
                    body := it.expression;
                    if body.body_flags & .ALREADY_MODIFIED continue;

                    if body.header.name == "get_os" {
                        new_statements : [..] *Code_Node;
                        array_add(*new_statements, compiler_get_nodes(#code { return .KERNEL; }));

                        body.block.statements = new_statements;
                        compiler_modify_procedure(w, body);
                    }
                }
            case .PHASE;
                mp := cast(*Message_Phase) message;

                phase_message := cast(*Message_Phase) message;
                if phase_message.phase == .READY_FOR_CUSTOM_LINK_COMMAND {
                    mp.executable_name = run_kernel_link_command(message.workspace, phase_message);
                    exe_name = mp.executable_name;
                }
        }
    }
    return exe_name;
}

message_loop_boot :: (w: Workspace) {
    while true {
        message := compiler_wait_for_message();
        if message.kind == {
            case .COMPLETE;  break;
            case .FAILED_IMPORT;
                m := cast(*Message_Failed_Import) message;
                if m.target_module_name == "Get_Os" {
                    provide_import(message.workspace, m, .FULL_TEXT, "get_os :: () -> Operating_Sytem_Tag { return .UEFI; }");
                }
            case .TYPECHECKED;
                mp := cast(*Message_Typechecked) message;
                for mp.procedure_bodies {
                    body := it.expression;
                    if body.body_flags & .ALREADY_MODIFIED continue;

                    if body.header.name == "get_os" {
                        new_statements : [..] *Code_Node;
                        array_add(*new_statements, compiler_get_nodes(#code { return .UEFI; }));

                        body.block.statements = new_statements;
                        compiler_modify_procedure(w, body);
                    }
                }
            case .PHASE;
                mp := cast(*Message_Phase) message;

                phase_message := cast(*Message_Phase) message;
                if phase_message.phase == .READY_FOR_CUSTOM_LINK_COMMAND {
                    mp.executable_name = run_boot_link_command(message.workspace, phase_message);
                }
        }
    }
}

run_kernel_link_command :: (w: Workspace, m: *Message_Phase) -> string {
    options := get_build_options(w);
    output_filename := tprint("%/%", ifx options.output_path else ".", options.output_executable_name);

    args: [..] string;
    array_add(*args, "lld-link.exe");

    array_add(*args, "-subsystem:native");
    array_add(*args, "-entry:main");
    array_add(*args, "-debug");
    array_add(*args, "-nodefaultlib");
    array_add(*args, "-base:0x7Fc000000000");
    // array_add(*args, "");

    // array_add(*args, "-nostdlib");
    // array_add(*args, "-e", "main");
    // array_add(*args, "-x", "kernel/linker.x");
    // array_add(*args, "kernel/stub.o");

    for m.compiler_generated_object_files array_add(*args, it);
    for m.user_libraries {
        lib := it;
        extension := path_extension(lib);
        if extension == "" {
            lib = tprint("%.a", lib);
        }
        array_add(*args, lib);
    }
    array_add(*args, tprint("%/kernel/stub.obj", #filepath));

    array_add(*args, tprint("-out:%", output_filename));

    result := run_command(..args);
    if result.exit_code != 0 {
        details: string;
        if result.type == {
            case .FAILED_TO_LAUNCH;
                details = "Could not launch linker.";
            case .SIGNALED;
                details = tprint("Linker caught signal %.", result.signal);
            case;
                details = tprint("Linker exit code %.", result.exit_code);
        }
        log_error("Error: Link step failed! %", details);
        compiler_set_workspace_status(.FAILED, w);
    }

    compiler_custom_link_command_is_complete(w);
    return output_filename;
}

run_linux_link_command :: (w: Workspace, m: *Message_Phase) -> string {
    options := get_build_options(w);
    output_filename := tprint("%/%", ifx options.output_path else ".", options.output_executable_name);

    args: [..] string;
    array_add(*args, "ld.lld.exe");

    array_add(*args, "-nostdlib");
    array_add(*args, "-e", "main");
    array_add(*args, "-x", "kernel/linker.x");
    array_add(*args, "kernel/stub.o");

    for m.compiler_generated_object_files array_add(*args, it);
    for m.user_libraries {
        lib := it;
        extension := path_extension(lib);
        if extension == "" {
            lib = tprint("%.a", lib);
        }
        array_add(*args, lib);
    }

    array_add(*args, "-o", output_filename);

    result := run_command(..args);
    if result.exit_code != 0 {
        details: string;
        if result.type == {
            case .FAILED_TO_LAUNCH;
                details = "Could not launch linker.";
            case .SIGNALED;
                details = tprint("Linker caught signal %.", result.signal);
            case;
                details = tprint("Linker exit code %.", result.exit_code);
        }
        log_error("Error: Link step failed! %", details);
        compiler_set_workspace_status(.FAILED, w);
    }

    compiler_custom_link_command_is_complete(w);
    return output_filename;
}

run_boot_link_command :: (w: Workspace, m: *Message_Phase) -> string {
    options := get_build_options(w);
    output_filename := tprint("%/boot.efi", ifx options.output_path else ".");

    args: [..] string;
    array_add(*args, "lld-link.exe");

    array_add(*args, "-subsystem:efi_application");
    array_add(*args, "-entry:efi_main");
    array_add(*args, "-debug");

    for m.compiler_generated_object_files array_add(*args, it);
    for m.user_libraries {
        lib := it;
        extension := path_extension(lib);
        if extension == "" {
            lib = tprint("%.a", lib);
        }
        array_add(*args, lib);
    }

    array_add(*args, "boot/entry.o");

    array_add(*args, tprint("-out:%", output_filename));

    result := run_command(..args);
    if result.exit_code != 0 {
        details: string;
        if result.type == {
            case .FAILED_TO_LAUNCH;
                details = "Could not launch linker.";
            case .SIGNALED;
                details = tprint("Linker caught signal %.", result.signal);
            case;
                details = tprint("Linker exit code %.", result.exit_code);
        }
        log_error("Error: Link step failed! %", details);
        compiler_set_workspace_status(.FAILED, w);
    }

    compiler_custom_link_command_is_complete(w);
    return output_filename;
}

#import "Compiler";
#import "Basic";
#import "String";
#import "Process";
#import "File";