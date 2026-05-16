
vc_path, link_path: string;
vc_include_path: string;
kit_root: string;
kit_root_include: string;
service_lib: string;

DO_BUILD :: false;

build_program :: (filepath: string) -> Input_File {
    output_path := tprint("%/%.exe", #filepath, path_strip_extension(filepath));
    #if DO_BUILD {
        args: [..]string;
        array_add(*args, tprint("%/cl.exe", link_path));
        array_add(*args, tprint("%/%", #filepath, filepath));
        array_add(*args, "/nologo");
        array_add(*args,
            tprint("/I%", vc_include_path),
            tprint("/I%\\um", kit_root_include),
            tprint("/I%\\ucrt", kit_root_include),
            tprint("/I%\\shared", kit_root_include),
        );
        array_add(*args,
            "/link",
            "/entry:main",
            "/nodefaultlib",
            tprint("/out:%", output_path),
            tprint("/libpath:%", vc_path),
            tprint("/libpath:%\\um\\x64", kit_root),
            tprint("/libpath:%\\ucrt\\x64", kit_root),
            service_lib,
        );
        // print("%\n", args);
        run_command(..args);
    }

    data, success := read_entire_file(output_path);
    assert(success);
    return .{ name=path_filename(output_path), data=.{data.count, data.data} };
}



build :: (service_lib_: string) -> []Input_File {
    service_lib = service_lib_;
    vc_path, link_path = find_visual_studio_in_a_ridiculous_garbage_way();
    vc_include_path = join(vc_path, "\\..\\..\\include");

    kit_root = find_windows_kit_root();
    kit_root_include = replace(kit_root, "Lib", "Include");

    output: [..]Input_File;

    array_add(*output, build_program("simple_exe/simple_exe.c"));
    array_add(*output, build_program("init/init.c"));
    return output;
}

#scope_file
#import "Windows_Resources";
#import "Basic";
#import "Process";
#import "String";
#import "Boot_Fs";
#import "File";