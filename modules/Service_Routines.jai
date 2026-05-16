
Service_Routines :: struct {
    data: string;
}

Service_Routine :: struct {
    name: string;
    service_index: u32;
    arg_count: u32;
}

for_expansion :: (sr: *Service_Routines, body: Code, flags: For_Flags) #expand {
    lines := split(sr.data, "\n");
    for lines {
        right := it;
        found, left, new_right := split_from_left(right, #char ",");
        assert(found);
        left = trim(left);

        num_args, success := parse_int(*new_right, u32);

        idx := it_index;
        {
            `it := Service_Routine.{ left, cast(u32)idx + 1, num_args };
            `it_index := idx;
            #insert body;
        }

        right = new_right;
    }
}

#if ACTUAL_OS != .NONE {
    get_service_routines :: () -> Service_Routines {
        #import "File";
        service_routines, success := read_entire_file(tprint("%/Service_Routines", #filepath));
        assert(success);
        return .{ service_routines };
    }
}

#scope_file
#import "Basic";
#import "String";
