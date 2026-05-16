
unsigned long long read_cr3() {
    unsigned long long result;
    asm("mov %%cr3, %0" : "=r"(result));
    return result;
}