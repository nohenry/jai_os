
int write() {
    return 0;
}

void _exit() {

}

void sigaction(void) {}
void backtrace(void) {}
void backtrace_symbols(void) {}
void sigemptyset(void) {}

int _fltused = 0x9875;

void* memcpy(char* dst, char* src, long long n) {
    void* r = dst;
    for (;n;--n) *dst++ = *src++;
    return r;
}

void* memset(char* ptr, int value, long long n) {
    void* r = ptr;
    for (;n;--n) *ptr++ = value & 0xFF;
    return r;
}

int memcmp(const void *s1, const void *s2, long long n) {
    const unsigned char *p1 = (const unsigned char *)s1;
    const unsigned char *p2 = (const unsigned char *)s2;

    for (long long i = 0; i < n; i++) {
        if (p1[i] != p2[i]) {
            return (p1[i] < p2[i]) ? -1 : 1;
        }
    }
    return 0; // All bytes are equal
}


void __chkstk() {}