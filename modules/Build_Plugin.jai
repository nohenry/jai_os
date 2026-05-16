//
// In order to work with the -plug option of Default_Metaprogram,
// you just need to define one procedure in your module:
//
//    get_plugin :: () -> *Metaprogram_Plugin { ... }
//
// The returned Metaprogram_Plugin tells the metaprogram what procedures
// should be called at various times.
//
get_plugin :: () -> *Metaprogram_Plugin {
    p := New(Metaprogram_Plugin);  // We are making this on the heap so you could have more than one instance of this plugin running.

    // You don't have to provide all of these hooks. You can leave them null
    // and they just won't be called.
    p.before_intercept  = before_intercept;
    p.add_source        = add_source;
    p.message           = message;
    p.finish            = finish;
    p.shutdown          = shutdown;
    p.handle_one_option = handle_one_option;
    p.log_help          = log_help;
    return p;
}

// 'before_intercept' is called after Build_Options have been set by the outer metaprogram,
// but before any source code has been added (so it is still legal to add build options).
// You should not add source code from 'start' or you will cause the metaprogram
// to fail. 
before_intercept :: (p: *Metaprogram_Plugin, flags: *Intercept_Flags) {
    print("Starting Build_Plugin. %\n", p.workspace);
}

// 'add_source' is called after all options have been set, but before the message loop begins.
// This is meant for you to add any initial source code you might want to add, or to do anything
// else that should only be done once Build_Options are totally finalized. (You can add
// more source later on if you want, too!)
add_source :: (p: *Metaprogram_Plugin) {
    print("In add_source() for Build_Plugin.\n");
}

// 'message' is called for each Compiler_Message received by the metaprogram.
message :: (p: *Metaprogram_Plugin, message: *Message) {
    // Based on the message.kind, you cast a message to its subtype
    // and then inspect the relevant data. There are a number of
    // different message types, defined in modules/Compiler.
    if message.kind == {
      case .PHASE;
        mp := cast(*Message_Phase) message;
        print("Now in phase: %\n", mp.phase);

        if mp.phase == .PRE_WRITE_EXECUTABLE {
            print(".... The executable name will be: '%'\n", mp.executable_name);
        }
        
      case .TYPECHECKED;
        tc := cast(*Message_Typechecked) message;
        print("Typechecked: % delcarations, % procedure headers, % procedure bodies, % structs, % others.\n", tc.declarations.count, tc.procedure_headers.count, tc.procedure_bodies.count, tc.structs.count, tc.others.count);
        
      case .COMPLETE;
        print("Got COMPLETE.\n");
    }
    
    num_messages += 1;
}

// 'finish' is called after all messages are processed. You can use this to
// generate an output report, write to a file, etc.
finish :: (p: *Metaprogram_Plugin) {
    print("Finishing Build_Plugin, which saw % messages.\n", num_messages);
}

// 'shutdown' is called when the metaprogram is about to exit. It may be somewhat
// redundant with 'finish', but, we are separating them out for now to be clean.
// You would de-initialize things here.
shutdown :: (p: *Metaprogram_Plugin) {
    print("Shutting down Build_Plugin.\n");
    free(p);
}


handle_one_option :: (p: *Metaprogram_Plugin, options: [] string, cursor: int) -> new_cursor: int {
    s := options[cursor];

    if s == {
      case "-option";
        if cursor >= options.count-1 {
            log_error("Command line: Missing argument to -option.\n");
            return cursor + 1;
        }

        arg := options[cursor+1];
        log("Example_Metaprogram sees that the argument to '%' is '%'.\n", s, arg);
        return cursor + 2;  // This tells the caller that the next argument to process is at cursor + 2.
    }

    return cursor;  // We did not handle anything, so we return the same cursor to tell the caller to try the next plugin.
}

log_help :: (p: *Metaprogram_Plugin) {
    log(HELP_STRING);
}

HELP_STRING :: #string DONE
-option arg        This is just an option. You pass it one argument.
DONE

#scope_module

num_messages := 0;

/*
The reason get_plugin() returns a pointer, rather than a Metaprogram_Plugin
by value, is that if you want to store things on the plugin structure itself,
you can, by doing this:

My_Plugin :: struct {
    #as using plugin: Metaprogram_Plugin;
    other_data: [100] u8;  // Or whatever.
}
*/

#import "Compiler";
#import "Basic";
