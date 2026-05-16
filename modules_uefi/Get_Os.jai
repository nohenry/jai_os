
// get_os :: () -> Operating_System_Tag { return .UEFI; };
// ACTUAL_OS :: #run get_os();

get_os :: () -> u32{ return 54; };
ACTUAL_OS :: 12;

#program_export SERVICE_TABLE: u64;
#program_export SERVICE_TABLE_ARGS: u64;