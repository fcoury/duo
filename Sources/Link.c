#include "Link.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <string.h>
#include <unistd.h>

// Private on Apple silicon. Weak imports allow the app to report missing support.
extern void *IOAVServiceCreateWithService(CFAllocatorRef, io_service_t) __attribute__((weak_import));
extern IOReturn IOAVServiceReadI2C(void *, uint32_t, uint32_t, void *, uint32_t) __attribute__((weak_import));
extern IOReturn IOAVServiceWriteI2C(void *, uint32_t, uint32_t, const void *, uint32_t) __attribute__((weak_import));

int isTarget(const uint8_t *b) {
    const uint8_t dell[] = {0,255,255,255,255,255,255,0,0x10,0xac};
    if (memcmp(b, dell, sizeof dell)) return 0;
    uint8_t sum = 0;
    for (int i=0; i<128; i++) sum += b[i];
    if (sum) return 0;
    // Product IDs can change between ports. Require the exact product name.
    for (int i=54; i<=108; i+=18) {
        if (memcmp(b+i, "\0\0\0\xfc\0", 5)) continue;
        char name[14] = {0};
        memcpy(name, b+i+5, 13);
        name[strcspn(name, "\r\n")] = 0;
        int n = (int)strlen(name);
        while (n && name[n-1]==' ') name[--n] = 0;
        if (!strcmp(name, "DELL U5226KW") || !strcmp(name, "U5226KW")) return 1;
    }
    return 0;
}

static int equals(io_service_t node, CFStringRef key, CFStringRef expected) {
    CFTypeRef value = IORegistryEntryCreateCFProperty(node, key, NULL, 0);
    if (!value) return 0;
    int match = CFEqual(expected, value);
    CFRelease(value);
    return match;
}

void closeLink(Link *link) {
    if (link->service) CFRelease(link->service);
    link->service = NULL;
}

int findDell(Link *out) {
    if (!IOAVServiceCreateWithService || !IOAVServiceReadI2C || !IOAVServiceWriteI2C) return -1;
    io_iterator_t nodes;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &nodes)) return -1;
    int matches = 0;
    io_service_t node;
    while ((node = IOIteratorNext(nodes))) {
        Link candidate = {.address = 0x37};
        if (equals(node, CFSTR("Location"), CFSTR("External")))
            candidate.service = IOAVServiceCreateWithService(NULL, node);
        if (candidate.service &&
            !IOAVServiceReadI2C(candidate.service, 0x50, 0, candidate.edid, 128) &&
            isTarget(candidate.edid) && ++matches == 1) {
            io_service_t parent;
            if (!IORegistryEntryGetParentEntry(node, kIOServicePlane, &parent)) {
                if (equals(parent, CFSTR("EPICProviderClass"), CFSTR("AppleDCPMCDP29XX")))
                    candidate.address = 0xb7;
                IOObjectRelease(parent);
            }
            *out = candidate;
        } else closeLink(&candidate);
        IOObjectRelease(node);
    }
    if (!IOIteratorIsValid(nodes)) matches = -1;
    IOObjectRelease(nodes);
    if (matches != 1) closeLink(out);
    return matches;
}

int exchange(Link *l, const uint8_t *frame, int count, uint8_t *reply, int size) {
    if (!l->service) return -1;
    if (!size) {
        uint8_t current[128];
        if (IOAVServiceReadI2C(l->service, 0x50, 0, current, 128) ||
            memcmp(l->edid, current, 128)) return -1;
    }
    usleep(45000);
    IOReturn rc = IOAVServiceWriteI2C(l->service, l->address, 0x51, frame, count);
    if (rc || !size) return rc;
    usleep(65000);
    return IOAVServiceReadI2C(l->service, l->address, 0x51, reply, size);
}
