#include <stdint.h>

typedef struct {
    void *service;
    uint32_t address;
    uint8_t edid[128];
} Link;

// Exactly one checksum-valid Dell target is required. Returns the match count.
int findDell(Link *out);
void closeLink(Link *link);
int exchange(Link *link, const uint8_t *frame, int count, uint8_t *reply, int size);
int isTarget(const uint8_t *bytes);
