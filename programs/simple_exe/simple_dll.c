#include <stdio.h>

int DllMain(
    void* hinstDLL,  // handle to DLL module
    int fdwReason,     // reason for calling function
    void* lpvReserved )  // reserved
{
    printf("dllmain\n");
    return 1;
}