#include <Windows.h>
// #define _WIN32_WINNT 0x0500
// #include <winternl.h>
#include <stdio.h>

int main() {
    // NtCreateFile(NULL, 0, 0, NULL, 0, 0, 0, 0, 0, NULL, 0);
    // NtExitProcess(4);
    // NtCreateFile();
    // return 69;
    while (1) {
        NtWriteFile(NULL, NULL, NULL, NULL, NULL, "simple_exe\n", sizeof( "simple_exe\n")-1, NULL, NULL);
        for (int i = 0; i < 10000; i++);
    }
}
