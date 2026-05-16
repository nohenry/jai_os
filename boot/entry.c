
extern void* image_handle;
extern void* system_table;
extern unsigned long long rsp_base;

extern int main(int argc, char** argv);

int efi_main(void* handle, void* table) {
    asm volatile("mov %%rsp, %0" : "=r"(rsp_base));
    image_handle = handle;
    system_table = table;

    return main(0, 0);
}


// int _fltused = 0x9875;

// void* memcpy(char* dst, char* src, long long n) {
//     void* r = dst;
//     for (;n;--n) *dst++ = *src++;
//     return r;
// }

// void* memset(char* ptr, int value, long long n) {
//     void* r = ptr;
//     for (;n;--n) *ptr++ = value & 0xFF;
//     return r;
// }

// int memcmp(const void *s1, const void *s2, long long n) {
//     const unsigned char *p1 = (const unsigned char *)s1;
//     const unsigned char *p2 = (const unsigned char *)s2;

//     for (long long i = 0; i < n; i++) {
//         if (p1[i] != p2[i]) {
//             return (p1[i] < p2[i]) ? -1 : 1;
//         }
//     }
//     return 0; // All bytes are equal
// }


// void __chkstk() {}
