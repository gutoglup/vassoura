// Read-only probe for issue #232: can APFS clones be told apart with
// ATTR_CMNEXT_CLONEID and ATTR_CMNEXT_PRIVATESIZE? Prints totals only: no file
// names, no contents, nothing is changed. The names are read by the kernel
// call and never stored or printed.
//
//   clang -O2 -o /tmp/clone-probe scripts/clone-probe/clone-probe.c
//   /tmp/clone-probe <folder> [more folders]
//
// Output: regular files seen, files sharing a clone id with another file, clone
// groups, logical bytes, and private bytes (bytes that no other file shares).
// Uses getattrlistbulk: getattrlist rejects the forkattr (CMNEXT) bits.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <fts.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <sys/attr.h>
#include <sys/vnode.h>
#include <sys/stat.h>

#ifndef ATTR_CMNEXT_PRIVATESIZE
#define ATTR_CMNEXT_PRIVATESIZE 0x00000008
#endif
#ifndef ATTR_CMNEXT_CLONEID
#define ATTR_CMNEXT_CLONEID 0x00000100
#endif

static int cmp_u64(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}

// Entry layout for this request, in order: length, returned set (20 bytes),
// name reference (8), object type (4), private size (8), clone id (8).
// The 8-byte fields are read with memcpy: they are not 8-aligned in the buffer.
#define OFF_OBJTYPE 32
#define OFF_PRIVATE 36
#define OFF_CLONEID 44

static uint64_t files = 0, shared_files = 0, groups = 0, private_total = 0, logical = 0, unreadable = 0;
static uint64_t *ids = NULL;
static size_t n = 0, cap = 0;

static void add_id(uint64_t id) {
    if (n == cap) {
        cap = cap ? cap * 2 : 1 << 16;
        ids = realloc(ids, cap * sizeof *ids);
        if (!ids) { perror("realloc"); exit(1); }
    }
    ids[n++] = id;
}

static void probe_dir(const char *path) {
    int fd = open(path, O_RDONLY | O_DIRECTORY);
    if (fd < 0) { unreadable++; return; }
    struct attrlist al;
    memset(&al, 0, sizeof al);
    al.bitmapcount = ATTR_BIT_MAP_COUNT;
    al.commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_NAME | ATTR_CMN_OBJTYPE;
    al.forkattr = ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_CLONEID;
    static char buf[1 << 16];
    for (;;) {
        int count = getattrlistbulk(fd, &al, buf, sizeof buf, 0);
        if (count < 0) { unreadable++; break; }
        if (count == 0) break;
        char *p = buf;
        for (int i = 0; i < count; i++) {
            uint32_t len = 0, objtype = 0;
            off_t priv = 0;
            uint64_t cid = 0;
            memcpy(&len, p, 4);
            memcpy(&objtype, p + OFF_OBJTYPE, 4);
            memcpy(&priv, p + OFF_PRIVATE, 8);
            memcpy(&cid, p + OFF_CLONEID, 8);
            if (objtype == VREG) {
                files++;
                private_total += (uint64_t)priv;
                add_id(cid);
            }
            p += len;
        }
    }
    close(fd);
}

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s <folder> ...\n", argv[0]); return 2; }

    for (int a = 1; a < argc; a++) {
        char *paths[] = { argv[a], NULL };
        FTS *fts = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
        if (!fts) { unreadable++; continue; }
        FTSENT *e;
        while ((e = fts_read(fts)) != NULL) {
            if (e->fts_info == FTS_D) probe_dir(e->fts_path);
            else if (e->fts_info == FTS_F) logical += (uint64_t)e->fts_statp->st_size;
        }
        fts_close(fts);
    }

    qsort(ids, n, sizeof *ids, cmp_u64);
    for (size_t i = 0; i < n;) {
        size_t j = i;
        while (j < n && ids[j] == ids[i]) j++;
        if (j - i > 1) { groups++; shared_files += j - i; }
        i = j;
    }

    printf("files\t%llu\n", (unsigned long long)files);
    printf("files_sharing_a_clone_id\t%llu\n", (unsigned long long)shared_files);
    printf("clone_groups\t%llu\n", (unsigned long long)groups);
    printf("logical_bytes\t%llu\n", (unsigned long long)logical);
    printf("private_bytes\t%llu\n", (unsigned long long)private_total);
    printf("unreadable\t%llu\n", (unsigned long long)unreadable);
    free(ids);
    return 0;
}
