#include "clover_wgsl.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    assert(argc == 3);
    FILE *f = fopen(argv[1], "rb");
    assert(f);
    assert(fseek(f, 0, SEEK_END) == 0);
    long length = ftell(f);
    assert(length >= 0);
    rewind(f);
    char *source = malloc((size_t)length + 1);
    assert(source);
    assert(fread(source, 1, (size_t)length, f) == (size_t)length);
    source[length] = 0;
    fclose(f);
    char *error = NULL;
    char *msl = clover_msl(source, &error);
    if (!msl) fprintf(stderr, "%s\n", error ? error : "no diagnostic");
    assert(msl && !error);
    assert(strstr(msl, "chromaVertex("));
    assert(strstr(msl, "chromaFragment("));
    assert(strstr(msl, "chromaStateFragment("));
    f = fopen(argv[2], "wb");
    assert(f);
    assert(fwrite(msl, 1, strlen(msl), f) == strlen(msl));
    fclose(f);
    clover_free(msl);
    free(source);
    assert(!clover_msl("invalid WGSL", &error));
    assert(error);
    clover_free(error);
    clover_free(NULL);
    puts("C ABI smoke passed");
    return 0;
}
