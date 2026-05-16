#include <Windows.h>

int main() {
    while (1) {
        NtWriteFile(NULL, NULL, NULL, NULL, NULL, "init\n", sizeof( "init\n") -1, NULL, NULL);
        for (int i = 0; i < 10000; i++);
    }
}
