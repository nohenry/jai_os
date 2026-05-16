#include <stdio.h>
#include <stddef.h>
#include <stdint.h>

typedef struct __attribute__((packed)) QXLBitmap {
    uint8_t format;
    uint8_t flags;
    uint32_t x;
    uint32_t y;
    uint32_t stride;
    uint64_t palette;
    uint64_t data; //data[0] ?
} QXLBitmap;


int main() {
    printf("offset: format:  %zu\n", offsetof(QXLBitmap, format));
    printf("offset: flags:   %zu\n", offsetof(QXLBitmap, flags));
    printf("offset: x:       %zu\n", offsetof(QXLBitmap, x));
    printf("offset: y:       %zu\n", offsetof(QXLBitmap, y));
    printf("offset: stride:  %zu\n", offsetof(QXLBitmap, stride));
    printf("offset: palette: %zu\n", offsetof(QXLBitmap, palette));
    printf("offset: data:    %zu\n", offsetof(QXLBitmap, data)); //data[0] ?
}