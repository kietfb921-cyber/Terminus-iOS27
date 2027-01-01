#import "ff_proc_mem.h"

#import "demo_target.h"
#import "krw.h"
#import "krw_private.h"

#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <pthread.h>
#import <stdlib.h>
#import <string.h>
#import <strings.h>
#import <sys/mman.h>
#import <time.h>
#import <unistd.h>

extern const void *_dyld_get_shared_cache_range(size_t *length);

static const uint64_t kFFPageSize = 0x4000ULL;
static const uint64_t kFFPageMask = 0x3fffULL;
static const uint64_t kFFTableMask = 0x0000ffffffffc000ULL;
static const uint64_t kFFBlockMask = 0x0000fffffe000000ULL;

typedef struct {
    uint64_t physicalStart;
    uint64_t virtualStart;
    uint64_t virtualEnd;
    uint32_t pageCount;
    BOOL valid;
} FFPAPTRange;

#define FF_PAPT_MAX 64
#define FF_TLB_SIZE 2048

typedef struct {
    uint64_t userPage;
    uint64_t kernelPage;
    uint64_t writeCheckedMs;
    pid_t pid;
    uint32_t gen;
    uint8_t writable; // 0 = unknown, 1 = verified RW, 2 = non-writable (RO/CoW)
} FFTLBEntry;

static uint64_t FFNowMonotonicMs(void) {
    struct timespec ts = {0, 0};
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
}

static struct {
    BOOL initialized;
    uint32_t vaBits;
    uint64_t paptTable;
    uint32_t paptCount;
    FFPAPTRange ranges[FF_PAPT_MAX];

    uint32_t taskMapOffset;
    uint32_t mapPmapOffset;
    BOOL hasVMELayout;
    uint32_t mapHdrLinkNextOffset;
    uint32_t vmeNextOffset;
    uint32_t vmeStartOffset;
    uint32_t vmeEndOffset;

    FFTargetProcessInfo target;
    BOOL hasTarget;
    uint32_t tlbGen;
    FFTLBEntry tlb[FF_TLB_SIZE];
} gMem;

static pthread_mutex_t gFFMemLock = PTHREAD_MUTEX_INITIALIZER;

static uint64_t FFCanonicalKernelPtr(uint64_t raw, uint32_t bits) {
    if (bits != 39 && bits != 42) return 0;
    const uint64_t mask = (UINT64_C(1) << bits) - 1;
    uint64_t value = raw & mask;
    return (value & (UINT64_C(1) << (bits - 1))) ? (value | ~mask) : value;
}

static uint64_t FFPreflightPtr(uint64_t raw, uint32_t bits) {
    uint64_t canonical = FFCanonicalKernelPtr(raw, bits);
    const uint64_t tagMask = UINT64_C(0x0f00000000000000);
    return bits == 42 ? (canonical & ~tagMask) | (raw & tagMask) : canonical;
}

static BOOL FFIsAperturePtr(uint64_t value, uint32_t bits) {
    return bits == 42 && value != 0 && value != UINT64_MAX &&
        (value >> 40) == UINT64_C(0xfffffd);
}

static BOOL FFIsPreflightPtr(uint64_t value, uint32_t bits) {
    uint64_t canonical = FFCanonicalKernelPtr(value, bits);
    if (!canonical || canonical == UINT64_MAX) return NO;
    const uint64_t tagMask = UINT64_C(0x0f00000000000000);
    uint64_t access = bits == 42 ? (canonical & ~tagMask) | (value & tagMask) : canonical;
    if (value != access) return NO;
    uint64_t top = canonical >> 32;
    return bits == 39
        ? (top >= UINT64_C(0xffffff80) && top <= UINT64_C(0xfffffffe))
        : (top >= UINT64_C(0xfffffc00) && top <= UINT64_C(0xfffffffe));
}

static uint64_t FFMappingPtr(uint64_t raw, uint32_t bits) {
    return FFIsAperturePtr(raw, bits) ? raw : FFPreflightPtr(raw, bits);
}

static BOOL FFIsMappingPtr(uint64_t value, uint32_t bits) {
    return FFIsAperturePtr(value, bits) || FFIsPreflightPtr(value, bits);
}

static BOOL FFKRead64(uint64_t kaddr, uint64_t *out) {
    if (!kaddr || !out) return NO;
    return krw_kreadbuf(kaddr, out, sizeof(*out)) == KRWStatusOK;
}

static BOOL FFKReadPtr(uint64_t kaddr, uint64_t *out) {
    uint64_t raw = 0;
    if (!FFKRead64(kaddr, &raw)) return NO;
    // ARM64 TTBR1 kernel pointers always keep bit 55 == 1 (even under PAC/TBI);
    // reject user-space addresses / small integers before canonical sign-extension.
    if ((raw & (UINT64_C(1) << 55)) == 0) return NO;
    uint64_t ptr = FFPreflightPtr(raw, gMem.vaBits);
    if (!FFIsPreflightPtr(ptr, gMem.vaBits)) return NO;
    *out = ptr;
    return YES;
}

static BOOL FFMapPhysicalPage(uint64_t physPage, uint64_t *outKernelPage) {
    if (!physPage || (physPage & kFFPageMask) != 0) return NO;
    for (uint32_t i = 0; i < gMem.paptCount; ++i) {
        FFPAPTRange *r = &gMem.ranges[i];
        if (!r->valid) continue;
        uint64_t span = (uint64_t)r->pageCount * kFFPageSize;
        if (physPage >= r->physicalStart && physPage < r->physicalStart + span) {
            uint64_t mapped = 0;
            if (__builtin_add_overflow(r->virtualStart, physPage - r->physicalStart, &mapped) ||
                !FFIsMappingPtr(mapped, gMem.vaBits)) {
                return NO;
            }
            *outKernelPage = mapped;
            return YES;
        }
    }
    return NO;
}

static BOOL FFWalkPmapWithDiag(uint64_t rootVA,
                                uint64_t userVA,
                                uint64_t * _Nullable outKernelVA,
                                FFMemReadStatus * _Nullable outStatus,
                                uint64_t * _Nullable outPTE,
                                uint32_t * _Nullable outLevel) {
    if (outStatus) *outStatus = FFMemReadErrVA;
    if (outPTE) *outPTE = 0;
    if (outLevel) *outLevel = 0;
    if (!rootVA || !userVA) return NO;
    if ((userVA & (UINT64_C(1) << 55)) != 0) return NO;
    // Userland virtual addresses live below 40/48-bit split (strip TBI top byte).
    uint64_t va = userVA & 0x0000ffffffffffffULL;
    if (va < 0x100000000ULL || va >= 0x0000800000000000ULL) return NO;

    const unsigned shifts[3] = {36, 25, 14};
    const uint64_t masks[3] = {
        gMem.vaBits == 42 ? 0x3fULL : 0x7ULL,
        0x7ffULL,
        0x7ffULL,
    };

    uint64_t tableVA = rootVA;
    for (unsigned level = 0; level < 3; ++level) {
        if (outLevel) *outLevel = level;
        uint64_t idx = (va >> shifts[level]) & masks[level];
        uint64_t pte = 0;
        if (!FFKRead64(tableVA + idx * 8, &pte)) {
            if (outStatus) *outStatus = FFMemReadErrKRW;
            return NO;
        }
        if (outPTE) *outPTE = pte;
        uint64_t type = pte & 3ULL;
        if (level < 2) {
            if (level == 1 && type == 1ULL) {
                // 32 MB L2 block descriptor on 16 KiB granule
                uint64_t blockPA = (pte & kFFBlockMask) + (va & 0x1ffffffULL);
                uint64_t kpage = 0;
                if (!FFMapPhysicalPage(blockPA & ~kFFPageMask, &kpage)) {
                    if (outStatus) *outStatus = FFMemReadErrPAPT;
                    return NO;
                }
                if (outKernelVA) *outKernelVA = kpage + (va & kFFPageMask);
                if (outStatus) *outStatus = FFMemReadOK;
                return YES;
            }
            if (type != 3ULL) {
                if (outStatus) *outStatus = FFMemReadErrPTENotResident;
                return NO;
            }
            uint64_t nextPA = pte & kFFTableMask;
            if (!FFMapPhysicalPage(nextPA, &tableVA)) {
                if (outStatus) *outStatus = FFMemReadErrPAPT;
                return NO;
            }
        } else {
            if (type != 3ULL) {
                if (outStatus) *outStatus = FFMemReadErrPTENotResident;
                return NO;
            }
            uint64_t pagePA = pte & kFFTableMask;
            uint64_t kpage = 0;
            if (!FFMapPhysicalPage(pagePA, &kpage)) {
                if (outStatus) *outStatus = FFMemReadErrPAPT;
                return NO;
            }
            if (outKernelVA) *outKernelVA = kpage + (va & kFFPageMask);
            if (outStatus) *outStatus = FFMemReadOK;
            return YES;
        }
    }
    return NO;
}

static BOOL FFWalkPmap(uint64_t rootVA, uint64_t userVA, uint64_t *outKernelVA) {
    return FFWalkPmapWithDiag(rootVA, userVA, outKernelVA, NULL, NULL, NULL);
}

static BOOL FFWalkPmapPTE(uint64_t rootVA, uint64_t userVA, uint64_t *outPTE) {
    if (!rootVA || !userVA || !outPTE) return NO;
    if ((userVA & (UINT64_C(1) << 55)) != 0) return NO;
    uint64_t va = userVA & 0x0000ffffffffffffULL;
    if (va < 0x100000000ULL || va >= 0x0000800000000000ULL) return NO;

    const unsigned shifts[3] = {36, 25, 14};
    const uint64_t masks[3] = {
        gMem.vaBits == 42 ? 0x3fULL : 0x7ULL,
        0x7ffULL,
        0x7ffULL,
    };

    uint64_t tableVA = rootVA;
    for (unsigned level = 0; level < 3; ++level) {
        uint64_t idx = (va >> shifts[level]) & masks[level];
        uint64_t pte = 0;
        if (!FFKRead64(tableVA + idx * 8, &pte)) return NO;
        uint64_t type = pte & 3ULL;
        if (level < 2) {
            if (level == 1 && type == 1ULL) {
                *outPTE = pte;
                return YES;
            }
            if (type != 3ULL) return NO;
            uint64_t nextPA = pte & kFFTableMask;
            if (!FFMapPhysicalPage(nextPA, &tableVA)) return NO;
        } else {
            if (type != 3ULL) return NO;
            *outPTE = pte;
            return YES;
        }
    }
    return NO;
}

static BOOL FFWalkPmapFull(uint64_t rootVA,
                           uint64_t userVA,
                           uint64_t *outKernelVA,
                           uint64_t *outPTE) {
    if (!rootVA || !userVA) return NO;
    if ((userVA & (UINT64_C(1) << 55)) != 0) return NO;
    uint64_t va = userVA & 0x0000ffffffffffffULL;
    if (va < 0x100000000ULL || va >= 0x0000800000000000ULL) return NO;

    const unsigned shifts[3] = {36, 25, 14};
    const uint64_t masks[3] = {
        gMem.vaBits == 42 ? 0x3fULL : 0x7ULL,
        0x7ffULL,
        0x7ffULL,
    };

    uint64_t tableVA = rootVA;
    for (unsigned level = 0; level < 3; ++level) {
        uint64_t idx = (va >> shifts[level]) & masks[level];
        uint64_t pte = 0;
        if (!FFKRead64(tableVA + idx * 8, &pte)) return NO;
        uint64_t type = pte & 3ULL;
        if (level < 2) {
            if (level == 1 && type == 1ULL) {
                uint64_t blockPA = (pte & kFFBlockMask) + (va & 0x1ffffffULL);
                uint64_t kpage = 0;
                if (!FFMapPhysicalPage(blockPA & ~kFFPageMask, &kpage)) return NO;
                if (outKernelVA) *outKernelVA = kpage + (va & kFFPageMask);
                if (outPTE) *outPTE = pte;
                return YES;
            }
            if (type != 3ULL) return NO;
            uint64_t nextPA = pte & kFFTableMask;
            if (!FFMapPhysicalPage(nextPA, &tableVA)) return NO;
        } else {
            if (type != 3ULL) return NO;
            uint64_t pagePA = pte & kFFTableMask;
            uint64_t kpage = 0;
            if (!FFMapPhysicalPage(pagePA, &kpage)) return NO;
            if (outKernelVA) *outKernelVA = kpage + (va & kFFPageMask);
            if (outPTE) *outPTE = pte;
            return YES;
        }
    }
    return NO;
}

static BOOL FFIsUserPageExecutable(const FFTargetProcessInfo *target, uint64_t userVA) {
    if (!target || !target->pmapRootVA || !userVA) return NO;
    uint64_t pte = 0;
    if (!FFWalkPmapPTE(target->pmapRootVA, userVA, &pte)) return NO;
    // ARM64 stage-1 PTE bit 54 is UXN (Unprivileged Execute Never): 0 => executable in EL0.
    return (pte & (UINT64_C(1) << 54)) == 0;
}

static inline BOOL FFIsPTEWritable(uint64_t pte) {
    // ARM64 stage-1 PTE bits [7:6] = AP[2:1]: AP[2] (bit 7) == 0 => RW (not RO/CoW), AP[1] (bit 6) == 1 => EL0.
    return (pte & (UINT64_C(1) << 7)) == 0 && (pte & (UINT64_C(1) << 6)) != 0;
}

static BOOL FFLoadPAPT(NSString **outError) {
    uint64_t countPtrPtr = 0, tablePtrPtr = 0;
    if (krw_aperture_pointers(&countPtrPtr, &tablePtrPtr) != KRWStatusOK) {
        if (outError) *outError = @"KRW physical aperture pointers unavailable";
        return NO;
    }
    uint64_t countPtr = 0, tablePtr = 0;
    if (!FFKReadPtr(countPtrPtr, &countPtr) ||
        !FFKReadPtr(tablePtrPtr, &tablePtr)) {
        if (outError) *outError = @"Failed to read PAPT table pointers";
        return NO;
    }
    uint64_t rawCount = 0;
    if (!FFKRead64(countPtr, &rawCount) || rawCount == 0 || rawCount > FF_PAPT_MAX) {
        if (outError) *outError = @"Invalid PAPT range count";
        return NO;
    }
    gMem.paptTable = tablePtr;
    gMem.paptCount = (uint32_t)rawCount;
    for (uint32_t i = 0; i < gMem.paptCount; ++i) {
        uint64_t entry = tablePtr + (uint64_t)i * 24ULL;
        uint64_t pStart = 0, rawVStart = 0, cnt = 0;
        if (!FFKRead64(entry, &pStart) ||
            !FFKRead64(entry + 8, &rawVStart) ||
            !FFKRead64(entry + 16, &cnt)) {
            gMem.ranges[i].valid = NO;
            continue;
        }
        uint64_t vStart = FFMappingPtr(rawVStart, gMem.vaBits);
        uint64_t span = 0, physEnd = 0, virtEnd = 0;
        if (!pStart || (pStart & kFFPageMask) || !cnt || cnt > 0x100000 ||
            !FFIsMappingPtr(vStart, gMem.vaBits) || (vStart & kFFPageMask) ||
            __builtin_mul_overflow(cnt, kFFPageSize, &span) ||
            __builtin_add_overflow(pStart, span, &physEnd) ||
            __builtin_add_overflow(vStart, span, &virtEnd) ||
            !FFIsMappingPtr(virtEnd - 1, gMem.vaBits)) {
            gMem.ranges[i].valid = NO;
            continue;
        }
        gMem.ranges[i].physicalStart = pStart;
        gMem.ranges[i].virtualStart = vStart;
        gMem.ranges[i].virtualEnd = virtEnd;
        gMem.ranges[i].pageCount = (uint32_t)cnt;
        gMem.ranges[i].valid = YES;
    }
    return YES;
}

static BOOL FFProbeSelfVMOffsets(NSString **outError) {
    const RCDemoLayout *layout = RCDemoCurrentLayout();
    if (!layout || !layout->self_task) {
        if (outError) *outError = @"RemoteCall layout not resolved";
        return NO;
    }

    // Lock a test page in our own address space to prove task->map->pmap offsets.
    void *testPage = mmap(NULL, kFFPageSize, PROT_READ | PROT_WRITE,
                          MAP_ANON | MAP_PRIVATE, -1, 0);
    if (testPage == MAP_FAILED) {
        if (outError) *outError = @"Failed to allocate probe page";
        return NO;
    }
    mlock(testPage, kFFPageSize);
    const uint64_t magic = 0x4153545241485544ULL;
    volatile uint64_t *slot = (volatile uint64_t *)((uint8_t *)testPage + 0x120);
    *slot = magic;
    __sync_synchronize();

    BOOL foundPmap = NO;
    const uint32_t mapCandidates[] = {0x28, 0x20, 0x30, 0x38};
    const uint32_t pmapCandidates[] = {0x58, 0x50, 0x48, 0x60, 0x68};
    for (size_t mi = 0; mi < sizeof(mapCandidates)/sizeof(mapCandidates[0]) && !foundPmap; ++mi) {
        uint64_t map = 0;
        if (!FFKReadPtr(layout->self_task + mapCandidates[mi], &map)) continue;
        for (size_t pi = 0; pi < sizeof(pmapCandidates)/sizeof(pmapCandidates[0]); ++pi) {
            uint64_t pmap = 0;
            if (!FFKReadPtr(map + pmapCandidates[pi], &pmap)) continue;
            uint64_t rawRootVA = 0, rootPA = 0;
            if (!FFKRead64(pmap, &rawRootVA) || !FFKRead64(pmap + 8, &rootPA)) continue;
            uint64_t rootVA = FFMappingPtr(rawRootVA, gMem.vaBits);
            if (!FFIsMappingPtr(rootVA, gMem.vaBits) || !rootPA ||
                (rootVA & kFFPageMask) != (rootPA & kFFPageMask)) continue;

            uint64_t kaddr = 0;
            uint64_t readback = 0;
            if (FFWalkPmap(rootVA, (uint64_t)(uintptr_t)slot, &kaddr) &&
                FFKRead64(kaddr, &readback) && readback == magic) {
                gMem.taskMapOffset = mapCandidates[mi];
                gMem.mapPmapOffset = pmapCandidates[pi];
                foundPmap = YES;
                break;
            }
        }
    }

    munlock(testPage, kFFPageSize);
    munmap(testPage, kFFPageSize);

    if (!foundPmap) {
        if (outError) *outError = @"Failed to prove task->map->pmap translation";
        return NO;
    }

    // Safely probe vm_map entry linked-list offsets on self_task->map without touching
    // 16KB-aligned non-entry addresses (hardware pmap scan fallback handles any XNU layout).
    uint64_t selfMap = 0;
    FFKReadPtr(layout->self_task + gMem.taskMapOffset, &selfMap);
    uint64_t selfMain = (uint64_t)(uintptr_t)_dyld_get_image_header(0);
    BOOL foundVME = NO;
    const uint32_t hdrOffsets[] = {0x10, 0x18, 0x20, 0x28, 0x30, 0x38};
    static const struct { uint32_t nextOff, startOff, endOff; } vmeLayouts[] = {
        {0x08, 0x10, 0x18},
        {0x00, 0x08, 0x10},
        {0x10, 0x18, 0x20},
        {0x18, 0x20, 0x28},
        {0x20, 0x28, 0x30},
    };
    for (size_t hi = 0; hi < sizeof(hdrOffsets) / sizeof(hdrOffsets[0]) && !foundVME; ++hi) {
        uint32_t hdrOff = hdrOffsets[hi];
        uint32_t nextPtrOff = hdrOff + 8;
        if (nextPtrOff == gMem.mapPmapOffset) continue;
        uint64_t entry = 0;
        if (!FFKReadPtr(selfMap + nextPtrOff, &entry) || (entry & 7ULL) != 0) continue;
        // Skip suspect 16KB-aligned values on first pass when raw offset wasn't a heap slab item
        if ((entry & kFFPageMask) == 0 && hdrOff == 0x10) continue;

        uint64_t firstWords[8] = {0};
        if (krw_kreadbuf(entry, firstWords, sizeof(firstWords)) != KRWStatusOK) continue;

        for (size_t li = 0; li < sizeof(vmeLayouts) / sizeof(vmeLayouts[0]) && !foundVME; ++li) {
            uint32_t noff = vmeLayouts[li].nextOff;
            uint32_t soff = vmeLayouts[li].startOff;
            uint32_t eoff = vmeLayouts[li].endOff;
            uint64_t s0 = firstWords[soff / 8];
            uint64_t e0 = firstWords[eoff / 8];
            if ((s0 & kFFPageMask) != 0 || (e0 & kFFPageMask) != 0 || e0 <= s0 || e0 > 0x0000800000000000ULL) {
                continue;
            }
            uint64_t sentinel = selfMap + hdrOff;
            uint64_t cur = entry;
            for (int step = 0; step < 512 && cur && cur != sentinel; ++step) {
                uint64_t start = 0, end = 0, next = 0;
                if (!FFKRead64(cur + soff, &start) ||
                    !FFKRead64(cur + eoff, &end) ||
                    !FFKReadPtr(cur + noff, &next)) break;
                if (start <= selfMain && selfMain < end && end > start) {
                    gMem.mapHdrLinkNextOffset = nextPtrOff;
                    gMem.vmeNextOffset = noff;
                    gMem.vmeStartOffset = soff;
                    gMem.vmeEndOffset = eoff;
                    foundVME = YES;
                    break;
                }
                if (next == cur) break;
                cur = next;
            }
        }
    }
    gMem.hasVMELayout = foundVME;
    if (!foundVME) {
        gMem.mapHdrLinkNextOffset = 0x18;
        gMem.vmeNextOffset = 0x08;
        gMem.vmeStartOffset = 0x10;
        gMem.vmeEndOffset = 0x18;
    }
    return YES;
}

BOOL FFProcMemInit(NSString **outError) {
    if (gMem.initialized) return YES;
    if (!krw_is_ready()) {
        if (outError) *outError = @"KRW is not active";
        return NO;
    }
    const RCDemoLayout *layout = RCDemoCurrentLayout();
    if (!layout) {
        if (outError) *outError = @"Target kernel layout not resolved";
        return NO;
    }
    memset(&gMem, 0, sizeof(gMem));
    gMem.vaBits = layout->kernel_va_bits;
    gMem.tlbGen = 1;

    if (!FFLoadPAPT(outError)) return NO;
    if (!FFProbeSelfVMOffsets(outError)) return NO;

    gMem.initialized = YES;
    return YES;
}

void FFProcMemInvalidateTarget(void) {
    pthread_mutex_lock(&gFFMemLock);
    memset(&gMem.target, 0, sizeof(gMem.target));
    gMem.hasTarget = NO;
    gMem.tlbGen++;
    if (gMem.tlbGen == 0) gMem.tlbGen = 1;
    pthread_mutex_unlock(&gFFMemLock);
}

void FFProcMemResetModules(void) {
    pthread_mutex_lock(&gFFMemLock);
    gMem.target.unityFrameworkBase = 0;
    gMem.target.unityFrameworkSize = 0;
    memset(gMem.target.unityFrameworkUUID, 0, sizeof(gMem.target.unityFrameworkUUID));
    gMem.target.hasUUID = NO;
    gMem.target.globalMetadataAddr = 0;
    gMem.target.globalMetadataSize = 0;
    gMem.tlbGen++;
    if (gMem.tlbGen == 0) gMem.tlbGen = 1;
    pthread_mutex_unlock(&gFFMemLock);
}

void FFProcMemFlushTLB(void) {
    pthread_mutex_lock(&gFFMemLock);
    gMem.tlbGen++;
    if (gMem.tlbGen == 0) gMem.tlbGen = 1;
    pthread_mutex_unlock(&gFFMemLock);
}

static BOOL FFMatchAnyKeyword(const char *procName, NSArray<NSString *> *keywords) {
    if (!procName || !procName[0]) return NO;
    if (strcasestr(procName, "freefire") != NULL || strcasestr(procName, "ffvn") != NULL) {
        return YES;
    }
    for (NSString *kw in keywords) {
        const char *k = kw.UTF8String;
        if (k && *k && strcasestr(procName, k) != NULL) return YES;
    }
    return NO;
}

static BOOL FFFindGameProcessInKernel(NSArray<NSString *> *keywords,
                                      pid_t *outPID,
                                      uint64_t *outProc,
                                      NSString **outSampleLog) {
    const RCDemoLayout *layout = RCDemoCurrentLayout();
    if (!layout || !layout->pid_hash_descriptor || layout->proc_name_count == 0) return NO;

    uint64_t desc = 0;
    if (!FFKRead64(layout->pid_hash_descriptor, &desc)) return NO;
    unsigned shift = (unsigned)((desc >> 48) & 0x3f);
    if (shift < 32 || shift > 63) return NO;
    uint64_t mask = UINT64_MAX >> shift;
    if (mask < 7 || mask > 65535 || (mask & (mask + 1)) != 0) return NO;

    uint64_t table = FFPreflightPtr(desc, layout->kernel_va_bits);
    if (!FFIsPreflightPtr(table, layout->kernel_va_bits)) return NO;

    size_t bucketCount = (size_t)(mask + 1);
    uint64_t *buckets = calloc(bucketCount, sizeof(uint64_t));
    if (!buckets) return NO;

    const size_t tableBytes = bucketCount * sizeof(uint64_t);
    for (size_t off = 0; off < tableBytes; off += 4096) {
        size_t chunk = (tableBytes - off) > 4096 ? 4096 : (tableBytes - off);
        krw_kreadbuf(table + off, ((uint8_t *)buckets) + off, chunk);
    }

    pid_t selfPID = getpid();
    pid_t matchedPID = -1;
    uint64_t matchedProc = 0;
    NSMutableArray<NSString *> *samples = outSampleLog ? [NSMutableArray array] : nil;
    uint32_t scannedCount = 0;

    for (size_t b = 0; b < bucketCount && matchedPID <= 1; ++b) {
        uint64_t rawLink = buckets[b];
        for (unsigned chain = 0; chain < 24 && rawLink; ++chain) {
            uint64_t link = FFPreflightPtr(rawLink, layout->kernel_va_bits);
            if (!FFIsPreflightPtr(link, layout->kernel_va_bits) || link < layout->proc_pid_hash_link) break;
            uint64_t proc = link - layout->proc_pid_hash_link;
            uint32_t pid = UINT32_MAX;
            if (krw_kreadbuf(proc + layout->proc_pid, &pid, sizeof(pid)) != KRWStatusOK || pid <= 1 || pid > 99999) break;
            scannedCount++;

            if ((pid_t)pid != selfPID) {
                char bestName[64] = {0};
                for (uint32_t ni = 0; ni < layout->proc_name_count; ++ni) {
                    char nm[64] = {0};
                    if (krw_kreadbuf(proc + layout->proc_name[ni], nm, 32) == KRWStatusOK) {
                        nm[31] = '\0';
                        if (strlen(nm) > strlen(bestName)) strlcpy(bestName, nm, sizeof(bestName));
                        if (FFMatchAnyKeyword(nm, keywords)) {
                            matchedPID = (pid_t)pid;
                            matchedProc = proc;
                            break;
                        }
                    }
                }
                if (matchedPID <= 1 && samples && samples.count < 10 && bestName[0] && pid > 60) {
                    if (strncmp(bestName, "com.apple.", 10) != 0 &&
                        strcmp(bestName, "SpringBoard") != 0 &&
                        strcmp(bestName, "backboardd") != 0) {
                        [samples addObject:[NSString stringWithFormat:@"%s(%u)", bestName, pid]];
                    }
                }
            }
            if (matchedPID > 1) break;
            if (!FFKRead64(link, &rawLink)) break;
        }
    }
    free(buckets);

    if (matchedPID <= 1 && samples && outSampleLog) {
        *outSampleLog = [NSString stringWithFormat:@"pidhashtbl %u proc (%@)",
                         scannedCount,
                         samples.count ? [samples componentsJoinedByString:@", "] : @"chỉ thấy system"];
    }
    if (matchedPID > 1) {
        if (outPID) *outPID = matchedPID;
        if (outProc) *outProc = matchedProc;
        return YES;
    }
    return NO;
}

static BOOL FFResolveTargetByNames(NSArray<NSString *> *names,
                                   const FFTargetProcessInfo * _Nullable cached,
                                   FFTargetProcessInfo *outInfo,
                                   NSString **outError) {
    if (!gMem.initialized && !FFProcMemInit(outError)) return NO;
    if (!outInfo) return NO;

    pid_t foundPID = -1;
    uint64_t directProc = 0;
    BOOL isSpringBoard = [names containsObject:@"SpringBoard"];
    if (isSpringBoard) {
        foundPID = RCDemoPIDForName("SpringBoard");
    } else {
        NSString *sampleLog = nil;
        if (!FFFindGameProcessInKernel(names, &foundPID, &directProc, &sampleLog)) {
            if (outError) *outError = sampleLog ?: @"Process not running";
            return NO;
        }
    }
    if (foundPID <= 1) {
        if (outError) *outError = @"Process not running";
        return NO;
    }

    if (cached && cached->pid == foundPID && cached->proc) {
        uint64_t checkProc = 0;
        if (RCDemoResolveProcByPID(foundPID, &checkProc, NULL) &&
            checkProc == cached->proc) {
            *outInfo = *cached;
            return YES;
        }
    }

    uint64_t proc = directProc, task = 0;
    if ((!proc && !RCDemoResolveProcByPID(foundPID, &proc, outError)) ||
        !RCDemoResolveTaskForProc(proc, &task, outError)) {
        return NO;
    }

    uint64_t vmMap = 0, pmap = 0;
    if (!FFKReadPtr(task + gMem.taskMapOffset, &vmMap) ||
        !FFKReadPtr(vmMap + gMem.mapPmapOffset, &pmap)) {
        if (outError) *outError = @"Failed to resolve target vm_map/pmap";
        return NO;
    }
    uint64_t rawRootVA = 0, rootPA = 0;
    if (!FFKRead64(pmap, &rawRootVA) || !FFKRead64(pmap + 8, &rootPA)) {
        if (outError) *outError = @"Failed to read target pmap root";
        return NO;
    }
    uint64_t rootVA = FFMappingPtr(rawRootVA, gMem.vaBits);
    if (!FFIsMappingPtr(rootVA, gMem.vaBits) || !rootPA) {
        if (outError) *outError = @"Invalid target pmap root";
        return NO;
    }

    FFTargetProcessInfo resolved = {0};
    resolved.pid = foundPID;
    resolved.proc = proc;
    resolved.task = task;
    resolved.vmMap = vmMap;
    resolved.pmap = pmap;
    resolved.pmapRootVA = rootVA;
    resolved.pmapRootPA = rootPA;
    *outInfo = resolved;
    return YES;
}

BOOL FFProcMemAttachByNames(NSArray<NSString *> *names,
                            FFTargetProcessInfo *outInfo,
                            NSString **outError) {
    pthread_mutex_lock(&gFFMemLock);
    FFTargetProcessInfo cachedCopy = gMem.target;
    BOOL hadTarget = gMem.hasTarget;
    pthread_mutex_unlock(&gFFMemLock);

    FFTargetProcessInfo resolved = {0};
    if (!FFResolveTargetByNames(names, hadTarget ? &cachedCopy : NULL, &resolved, outError)) {
        return NO;
    }
    pthread_mutex_lock(&gFFMemLock);
    if (!gMem.hasTarget || gMem.target.pid != resolved.pid || gMem.target.proc != resolved.proc) {
        gMem.target = resolved;
        gMem.hasTarget = YES;
        gMem.tlbGen++;
    }
    if (outInfo) *outInfo = gMem.target;
    pthread_mutex_unlock(&gFFMemLock);
    return YES;
}

BOOL FFProcMemAttachHandle(NSArray<NSString *> *names,
                           FFTargetProcessInfo *outInfo,
                           NSString **outError) {
    return FFResolveTargetByNames(names, NULL, outInfo, outError);
}

static BOOL FFTranslateVAForTargetEx(const FFTargetProcessInfo *target,
                                     uint64_t userVA,
                                     BOOL bypassTLB,
                                     uint64_t *outKernelVA) {
    if (!target || !target->pmapRootVA || !outKernelVA) return NO;
    if ((userVA & (UINT64_C(1) << 55)) != 0) return NO;
    userVA &= 0x0000ffffffffffffULL;
    if (userVA < 0x100000000ULL || userVA >= 0x0000800000000000ULL) return NO;
    uint64_t userPage = userVA & ~kFFPageMask;
    uint32_t slotIdx = (uint32_t)(((userPage >> 14) ^ (uint64_t)target->pid) & (FF_TLB_SIZE - 1));
    pthread_mutex_lock(&gFFMemLock);
    FFTLBEntry *e = &gMem.tlb[slotIdx];
    if (!bypassTLB && e->gen == gMem.tlbGen && e->pid == target->pid && e->userPage == userPage) {
        *outKernelVA = e->kernelPage + (userVA & kFFPageMask);
        pthread_mutex_unlock(&gFFMemLock);
        return YES;
    }
    uint32_t genSnap = gMem.tlbGen ? gMem.tlbGen : 1;
    pthread_mutex_unlock(&gFFMemLock);

    uint64_t kaddr = 0;
    if (!FFWalkPmap(target->pmapRootVA, userVA, &kaddr)) {
        pthread_mutex_lock(&gFFMemLock);
        e = &gMem.tlb[slotIdx];
        if (e->pid == target->pid && e->userPage == userPage) {
            e->gen = 0;
        }
        pthread_mutex_unlock(&gFFMemLock);
        return NO;
    }

    uint64_t newKPage = kaddr & ~kFFPageMask;
    pthread_mutex_lock(&gFFMemLock);
    e = &gMem.tlb[slotIdx];
    if (bypassTLB && e->gen == gMem.tlbGen && e->pid == target->pid &&
        e->userPage == userPage && e->kernelPage != newKPage) {
        // Physical page remapped while cached: invalidate all cached translations.
        gMem.tlbGen++;
        if (gMem.tlbGen == 0) gMem.tlbGen = 1;
        genSnap = gMem.tlbGen;
    }
    e->userPage = userPage;
    e->kernelPage = newKPage;
    e->pid = target->pid;
    e->gen = genSnap;
    e->writable = 0;
    e->writeCheckedMs = 0;
    pthread_mutex_unlock(&gFFMemLock);
    *outKernelVA = kaddr;
    return YES;
}

static BOOL FFTranslateWritableVAForTarget(const FFTargetProcessInfo *target,
                                           uint64_t userVA,
                                           uint64_t *outKernelVA) {
    if (!target || !target->pmapRootVA || !outKernelVA) return NO;
    if ((userVA & (UINT64_C(1) << 55)) != 0) return NO;
    userVA &= 0x0000ffffffffffffULL;
    if (userVA < 0x100000000ULL || userVA >= 0x0000800000000000ULL) return NO;
    uint64_t userPage = userVA & ~kFFPageMask;
    uint32_t slotIdx = (uint32_t)(((userPage >> 14) ^ (uint64_t)target->pid) & (FF_TLB_SIZE - 1));
    uint64_t nowMs = FFNowMonotonicMs();

    pthread_mutex_lock(&gFFMemLock);
    FFTLBEntry *e = &gMem.tlb[slotIdx];
    if (e->gen == gMem.tlbGen && e->pid == target->pid && e->userPage == userPage && e->writable != 0) {
        if (e->writable == 2) {
            pthread_mutex_unlock(&gFFMemLock);
            return NO;
        }
        if ((nowMs - e->writeCheckedMs) < 30000ULL) {
            *outKernelVA = e->kernelPage + (userVA & kFFPageMask);
            pthread_mutex_unlock(&gFFMemLock);
            return YES;
        }
    }
    uint32_t genSnap = gMem.tlbGen ? gMem.tlbGen : 1;
    pthread_mutex_unlock(&gFFMemLock);

    uint64_t kaddr = 0, pte = 0;
    if (!FFWalkPmapFull(target->pmapRootVA, userVA, &kaddr, &pte)) {
        pthread_mutex_lock(&gFFMemLock);
        e = &gMem.tlb[slotIdx];
        if (e->pid == target->pid && e->userPage == userPage) {
            e->gen = 0;
            e->writable = 0;
        }
        pthread_mutex_unlock(&gFFMemLock);
        return NO;
    }

    BOOL writable = FFIsPTEWritable(pte);
    uint64_t newKPage = kaddr & ~kFFPageMask;
    pthread_mutex_lock(&gFFMemLock);
    e = &gMem.tlb[slotIdx];
    if (e->gen == gMem.tlbGen && e->pid == target->pid &&
        e->userPage == userPage && e->kernelPage != newKPage) {
        gMem.tlbGen++;
        if (gMem.tlbGen == 0) gMem.tlbGen = 1;
        genSnap = gMem.tlbGen;
    }
    e->userPage = userPage;
    e->kernelPage = newKPage;
    e->pid = target->pid;
    e->gen = genSnap;
    e->writable = writable ? 1 : 2;
    e->writeCheckedMs = nowMs;
    pthread_mutex_unlock(&gFFMemLock);
    if (!writable) return NO;
    *outKernelVA = kaddr;
    return YES;
}

static BOOL FFTranslateVAForTarget(const FFTargetProcessInfo *target,
                                   uint64_t userVA,
                                   uint64_t *outKernelVA) {
    return FFTranslateVAForTargetEx(target, userVA, NO, outKernelVA);
}

BOOL FFProcMemTranslateVA(uint64_t userVA, uint64_t *outKernelVA) {
    if (!gMem.hasTarget) return NO;
    return FFTranslateVAForTarget(&gMem.target, userVA, outKernelVA);
}

BOOL FFProcMemReadForTarget(const FFTargetProcessInfo *target, uint64_t userVA, void *output, size_t size) {
    if (!target || !target->pmapRootVA) return NO;
    if (size == 0) return YES;
    if (!output) return NO;
    uint8_t *dst = (uint8_t *)output;
    uint64_t cursor = userVA;
    size_t remaining = size;
    while (remaining > 0) {
        uint64_t kva = 0;
        if (!FFTranslateVAForTarget(target, cursor, &kva)) return NO;
        size_t pageLeft = (size_t)(kFFPageSize - (cursor & kFFPageMask));
        size_t chunk = remaining < pageLeft ? remaining : pageLeft;
        if (krw_kreadbuf(kva, dst, chunk) != KRWStatusOK) {
            uint64_t userPage = cursor & ~kFFPageMask;
            uint32_t slotIdx = (uint32_t)(((userPage >> 14) ^ (uint64_t)target->pid) & (FF_TLB_SIZE - 1));
            pthread_mutex_lock(&gFFMemLock);
            if (gMem.tlb[slotIdx].pid == target->pid && gMem.tlb[slotIdx].userPage == userPage) {
                gMem.tlb[slotIdx].gen = 0;
            }
            pthread_mutex_unlock(&gFFMemLock);
            return NO;
        }
        cursor += chunk;
        dst += chunk;
        remaining -= chunk;
    }
    return YES;
}

BOOL FFProcMemWriteForTarget(const FFTargetProcessInfo *target, uint64_t userVA, const void *input, size_t size) {
    if (!target || !target->pmapRootVA) return NO;
    if (size == 0) return YES;
    if (!input) return NO;
    const uint8_t *src = (const uint8_t *)input;
    uint64_t cursor = userVA;
    size_t remaining = size;
    while (remaining > 0) {
        uint64_t kva = 0;
        if (!FFTranslateWritableVAForTarget(target, cursor, &kva)) {
            FFProcMemFlushTLB();
            if (!FFTranslateWritableVAForTarget(target, cursor, &kva)) return NO;
        }
        size_t pageLeft = (size_t)(kFFPageSize - (cursor & kFFPageMask));
        size_t chunk = remaining < pageLeft ? remaining : pageLeft;
        if (krw_kwritebuf(kva, src, chunk) != KRWStatusOK) {
            uint64_t userPage = (cursor & 0x0000ffffffffffffULL) & ~kFFPageMask;
            uint32_t slotIdx = (uint32_t)(((userPage >> 14) ^ (uint64_t)target->pid) & (FF_TLB_SIZE - 1));
            pthread_mutex_lock(&gFFMemLock);
            if (gMem.tlb[slotIdx].pid == target->pid && gMem.tlb[slotIdx].userPage == userPage) {
                gMem.tlb[slotIdx].gen = 0;
            }
            pthread_mutex_unlock(&gFFMemLock);
            return NO;
        }
        cursor += chunk;
        src += chunk;
        remaining -= chunk;
    }
    return YES;
}

BOOL FFProcMemWriteNoReadbackForTarget(const FFTargetProcessInfo *target, uint64_t userVA, const void *input, size_t size) {
    if (!target || !target->pmapRootVA) return NO;
    if (size == 0) return YES;
    if (!input) return NO;
    if (!krw_uses_socket_carrier()) {
        return FFProcMemWriteForTarget(target, userVA, input, size);
    }
    const uint8_t *src = (const uint8_t *)input;
    uint64_t cursor = userVA;
    size_t remaining = size;
    while (remaining > 0) {
        uint64_t kva = 0;
        if (!FFTranslateWritableVAForTarget(target, cursor, &kva)) {
            FFProcMemFlushTLB();
            if (!FFTranslateWritableVAForTarget(target, cursor, &kva)) return NO;
        }
        size_t pageLeft = (size_t)(kFFPageSize - (cursor & kFFPageMask));
        size_t chunk = remaining < pageLeft ? remaining : pageLeft;
        size_t pos = 0;
        uint64_t userPage = (cursor & 0x0000ffffffffffffULL) & ~kFFPageMask;
        uint32_t slotIdx = (uint32_t)(((userPage >> 14) ^ (uint64_t)target->pid) & (FF_TLB_SIZE - 1));
        while (pos < chunk) {
            uint64_t addr = kva + pos;
            size_t rem = chunk - pos;
            if ((addr & 7ULL) == 0 && rem >= 8) {
                uint64_t word = 0;
                memcpy(&word, src + pos, 8);
                if (krw_kwrite64_exact_noreadback(addr, word) != KRWStatusOK) {
                    pthread_mutex_lock(&gFFMemLock);
                    if (gMem.tlb[slotIdx].pid == target->pid && gMem.tlb[slotIdx].userPage == userPage) gMem.tlb[slotIdx].gen = 0;
                    pthread_mutex_unlock(&gFFMemLock);
                    return NO;
                }
                pos += 8;
            } else if ((addr & 3ULL) == 0 && rem >= 4) {
                uint32_t word32 = 0;
                memcpy(&word32, src + pos, 4);
                if (krw_kwrite32_noreadback(addr, word32) != KRWStatusOK) {
                    pthread_mutex_lock(&gFFMemLock);
                    if (gMem.tlb[slotIdx].pid == target->pid && gMem.tlb[slotIdx].userPage == userPage) gMem.tlb[slotIdx].gen = 0;
                    pthread_mutex_unlock(&gFFMemLock);
                    return NO;
                }
                pos += 4;
            } else {
                uint64_t off = addr & 7ULL;
                size_t n = (size_t)(8ULL - off);
                if (n > rem) n = rem;
                uint64_t aligned = addr & ~7ULL;
                uint64_t word = 0;
                if (!FFKRead64(aligned, &word)) {
                    pthread_mutex_lock(&gFFMemLock);
                    if (gMem.tlb[slotIdx].pid == target->pid && gMem.tlb[slotIdx].userPage == userPage) gMem.tlb[slotIdx].gen = 0;
                    pthread_mutex_unlock(&gFFMemLock);
                    return NO;
                }
                memcpy(((uint8_t *)&word) + off, src + pos, n);
                if (krw_kwrite64_exact_noreadback(aligned, word) != KRWStatusOK) {
                    pthread_mutex_lock(&gFFMemLock);
                    if (gMem.tlb[slotIdx].pid == target->pid && gMem.tlb[slotIdx].userPage == userPage) gMem.tlb[slotIdx].gen = 0;
                    pthread_mutex_unlock(&gFFMemLock);
                    return NO;
                }
                pos += n;
            }
        }
        cursor += chunk;
        src += chunk;
        remaining -= chunk;
    }
    return YES;
}

uint64_t FFProcReadU64ForTarget(const FFTargetProcessInfo *target, uint64_t userVA) {
    uint64_t v = 0;
    return FFProcMemReadForTarget(target, userVA, &v, sizeof(v)) ? v : 0;
}

float FFProcReadF32ForTarget(const FFTargetProcessInfo *target, uint64_t userVA) {
    float v = 0.0f;
    return FFProcMemReadForTarget(target, userVA, &v, sizeof(v)) ? v : 0.0f;
}

BOOL FFProcMemRead(uint64_t userVA, void *output, size_t size) {
    if (!gMem.hasTarget) return NO;
    return FFProcMemReadForTarget(&gMem.target, userVA, output, size);
}

BOOL FFProcMemWrite(uint64_t userVA, const void *input, size_t size) {
    if (!gMem.hasTarget) return NO;
    return FFProcMemWriteForTarget(&gMem.target, userVA, input, size);
}

BOOL FFProcMemWriteNoReadback(uint64_t userVA, const void *input, size_t size) {
    if (!gMem.hasTarget) return NO;
    return FFProcMemWriteNoReadbackForTarget(&gMem.target, userVA, input, size);
}

uint64_t FFProcReadU64(uint64_t userVA) {
    uint64_t v = 0;
    return FFProcMemRead(userVA, &v, sizeof(v)) ? v : 0;
}

FFMemReadStatus FFProcMemDiagnoseVA(uint64_t userVA, uint64_t *outPTE, uint32_t *outLevel) {
    if (outPTE) *outPTE = 0;
    if (outLevel) *outLevel = 0;
    if (!gMem.hasTarget || !gMem.target.pmapRootVA) return FFMemReadErrKRW;
    FFMemReadStatus st = FFMemReadErrVA;
    FFWalkPmapWithDiag(gMem.target.pmapRootVA, userVA, NULL, &st, outPTE, outLevel);
    return st;
}

BOOL FFProcMemReadU64Status(uint64_t userVA,
                            uint64_t *outValue,
                            FFMemReadStatus *outStatus,
                            uint64_t *outPTE) {
    uint64_t v = 0;
    if (FFProcMemRead(userVA, &v, sizeof(v))) {
        if (outValue) *outValue = v;
        if (outStatus) *outStatus = FFMemReadOK;
        if (outPTE) *outPTE = 0;
        return YES;
    }
    if (outValue) *outValue = 0;
    uint64_t pte = 0;
    FFMemReadStatus st = FFProcMemDiagnoseVA(userVA, &pte, NULL);
    if (outStatus) *outStatus = st;
    if (outPTE) *outPTE = pte;
    return NO;
}

NSString *FFMemReadStatusDescription(FFMemReadStatus status, uint64_t pte) {
    switch (status) {
        case FFMemReadOK:
            return @"ok";
        case FFMemReadErrVA:
            return @"bad_va";
        case FFMemReadErrKRW:
            return @"krw_err";
        case FFMemReadErrPTENotResident:
            if ((pte & (UINT64_C(1) << 62)) != 0) {
                return [NSString stringWithFormat:@"comp(pte=%#llx)", pte];
            }
            if (pte == 0) {
                return @"unmapped(0)";
            }
            return [NSString stringWithFormat:@"nonres(pte=%#llx)", pte];
        case FFMemReadErrPAPT:
            return [NSString stringWithFormat:@"papt_miss(pte=%#llx)", pte];
    }
    return @"err";
}
uint32_t FFProcReadU32(uint64_t userVA) {
    uint32_t v = 0;
    return FFProcMemRead(userVA, &v, sizeof(v)) ? v : 0;
}
int32_t FFProcReadS32(uint64_t userVA) {
    int32_t v = 0;
    return FFProcMemRead(userVA, &v, sizeof(v)) ? v : 0;
}
float FFProcReadF32(uint64_t userVA) {
    float v = 0.0f;
    return FFProcMemRead(userVA, &v, sizeof(v)) ? v : 0.0f;
}
uint8_t FFProcReadU8(uint64_t userVA) {
    uint8_t v = 0;
    return FFProcMemRead(userVA, &v, sizeof(v)) ? v : 0;
}
uint16_t FFProcReadU16(uint64_t userVA) {
    uint16_t v = 0;
    return FFProcMemRead(userVA, &v, sizeof(v)) ? v : 0;
}

NSString *FFProcReadIL2CPPString(uint64_t strObjVA, NSUInteger maxChars) {
    if (strObjVA < 0x100000000ULL) return nil;
    uint32_t len = FFProcReadU32(strObjVA + 0x10);
    if (len == 0 || len > maxChars) return nil;
    unichar buf[128] = {0};
    NSUInteger count = len < 127 ? len : 127;
    if (!FFProcMemRead(strObjVA + 0x14, buf, count * sizeof(unichar))) return nil;
    return [[NSString alloc] initWithCharacters:buf length:count];
}

BOOL FFProcReadCStringForTarget(const FFTargetProcessInfo *target,
                                uint64_t userVA,
                                char *outBuf,
                                size_t maxBytes) {
    if (!outBuf || maxBytes == 0) return NO;
    outBuf[0] = '\0';
    if (!target || !target->pmapRootVA || maxBytes < 2) return NO;
    if ((userVA & (UINT64_C(1) << 55)) != 0) return NO;
    uint64_t cursor = userVA & 0x0000ffffffffffffULL;
    if (cursor < 0x100000000ULL || cursor >= 0x0000800000000000ULL) return NO;

    size_t written = 0;
    size_t remaining = maxBytes - 1;
    while (remaining > 0) {
        uint64_t kva = 0;
        BOOL flushed = NO;
        if (!FFTranslateVAForTarget(target, cursor, &kva)) {
            FFProcMemFlushTLB();
            flushed = YES;
            if (!FFTranslateVAForTargetEx(target, cursor, YES, &kva)) {
                outBuf[0] = '\0';
                return NO;
            }
        }
        size_t pageLeft = (size_t)(kFFPageSize - (cursor & kFFPageMask));
        size_t chunk = (remaining < pageLeft) ? remaining : pageLeft;
        uint8_t tmp[256];
        if (chunk > sizeof(tmp)) chunk = sizeof(tmp);
        if (krw_kreadbuf(kva, tmp, chunk) != KRWStatusOK) {
            uint64_t userPage = cursor & ~kFFPageMask;
            uint32_t slotIdx = (uint32_t)(((userPage >> 14) ^ (uint64_t)target->pid) & (FF_TLB_SIZE - 1));
            pthread_mutex_lock(&gFFMemLock);
            if (gMem.tlb[slotIdx].pid == target->pid && gMem.tlb[slotIdx].userPage == userPage) {
                gMem.tlb[slotIdx].gen = 0;
            }
            pthread_mutex_unlock(&gFFMemLock);
            if (!flushed) {
                FFProcMemFlushTLB();
                if (FFTranslateVAForTargetEx(target, cursor, YES, &kva) &&
                    krw_kreadbuf(kva, tmp, chunk) == KRWStatusOK) {
                    goto scan_cstr_chunk;
                }
            }
            outBuf[0] = '\0';
            return NO;
        }
    scan_cstr_chunk:;
        const void *nul = memchr(tmp, '\0', chunk);
        if (nul != NULL) {
            size_t len = (size_t)((const uint8_t *)nul - tmp);
            if (len > 0) memcpy(outBuf + written, tmp, len);
            outBuf[written + len] = '\0';
            return YES;
        }
        memcpy(outBuf + written, tmp, chunk);
        written += chunk;
        cursor += chunk;
        remaining -= chunk;
    }
    outBuf[written] = '\0';
    return YES;
}

BOOL FFProcReadCString(uint64_t userVA, char *outBuf, size_t maxBytes) {
    if (!gMem.hasTarget) {
        if (outBuf && maxBytes > 0) outBuf[0] = '\0';
        return NO;
    }
    return FFProcReadCStringForTarget(&gMem.target, userVA, outBuf, maxBytes);
}

static BOOL FFCheckMachOIsUnityFramework(uint64_t base,
                                        uint64_t *outSize,
                                        uint8_t outUUID[16],
                                        BOOL *outHasUUID) {
    struct mach_header_64 hdr = {0};
    if (!FFProcMemRead(base, &hdr, sizeof(hdr))) return NO;
    if (hdr.magic != MH_MAGIC_64 || hdr.sizeofcmds > 65536 || hdr.ncmds > 512) return NO;

    uint8_t *cmds = calloc(1, hdr.sizeofcmds);
    if (!cmds) return NO;
    BOOL isUF = NO;
    uint64_t maxEnd = 0;
    uint64_t textVmAddr = 0;
    uint64_t textSectAddr = 0;
    BOOL hasTextSeg = NO;
    BOOL hasUUID = NO;
    if (FFProcMemRead(base + sizeof(hdr), cmds, hdr.sizeofcmds)) {
        uint32_t off = 0;
        for (uint32_t i = 0; i < hdr.ncmds && off + 8 <= hdr.sizeofcmds; ++i) {
            const struct load_command *lc = (const struct load_command *)(cmds + off);
            if (lc->cmdsize < 8 || off + lc->cmdsize > hdr.sizeofcmds) break;
            if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(struct segment_command_64)) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
                if (strcmp(seg->segname, "__TEXT") == 0) {
                    textVmAddr = seg->vmaddr;
                    hasTextSeg = YES;
                    const struct section_64 *secs = (const struct section_64 *)((const uint8_t *)seg + sizeof(*seg));
                    uint32_t maxSecs = (lc->cmdsize - sizeof(*seg)) / sizeof(struct section_64);
                    uint32_t nsecs = seg->nsects < maxSecs ? seg->nsects : maxSecs;
                    for (uint32_t s = 0; s < nsecs; ++s) {
                        if (strncmp(secs[s].sectname, "__text", 16) == 0 && secs[s].size > 0) {
                            textSectAddr = secs[s].addr;
                            break;
                        }
                    }
                }
                if (strcmp(seg->segname, "__PAGEZERO") != 0) {
                    uint64_t segEnd = seg->vmaddr + seg->vmsize;
                    if (segEnd > maxEnd) maxEnd = segEnd;
                }
            } else if (lc->cmd == LC_ID_DYLIB && lc->cmdsize >= sizeof(struct dylib_command)) {
                const struct dylib_command *dc = (const struct dylib_command *)lc;
                uint32_t noff = dc->dylib.name.offset;
                if (noff < lc->cmdsize) {
                    const char *name = (const char *)(cmds + off + noff);
                    size_t maxLen = lc->cmdsize - noff;
                    if (strnlen(name, maxLen) > 0 && strstr(name, "UnityFramework") != NULL) {
                        isUF = YES;
                    }
                }
            } else if (lc->cmd == LC_UUID && lc->cmdsize >= sizeof(struct uuid_command)) {
                const struct uuid_command *uc = (const struct uuid_command *)lc;
                memcpy(outUUID, uc->uuid, 16);
                hasUUID = YES;
            }
            off += lc->cmdsize;
        }
    }
    free(cmds);
    if (isUF && maxEnd > 0x1000000) {
        // Reject temporary non-executable file mmaps of UnityFramework (e.g. startup hash verification)
        uint64_t textSectVA = (hasTextSeg && textSectAddr >= textVmAddr)
            ? (base + (textSectAddr - textVmAddr)) : 0;
        BOOL isExec = FFIsUserPageExecutable(&gMem.target, base) ||
                      (textSectVA != 0 && FFIsUserPageExecutable(&gMem.target, textSectVA));
        if (!isExec) return NO;

        if (outSize) *outSize = maxEnd;
        if (outHasUUID) *outHasUUID = hasUUID;
        return YES;
    }
    return NO;
}

static BOOL FFScanPmapForGameModules(const FFTargetProcessInfo *target,
                                       uint64_t *ioUfBase,
                                       uint64_t *ioUfSize,
                                       uint8_t outUUID[16],
                                       BOOL *ioHasUUID,
                                       uint64_t *ioMetaAddr,
                                       uint64_t *ioMetaSize) {
    if (!target || !target->pmapRootVA) return NO;

    // Identify shared cache bounds if shared across processes on this boot (skip scanning Apple frameworks).
    size_t scLen = 0;
    uint64_t scStart = (uint64_t)(uintptr_t)_dyld_get_shared_cache_range(&scLen);
    uint64_t scEnd = (scStart && scLen > 0x10000000ULL) ? (scStart + (uint64_t)scLen) : 0;
    if (scStart && scEnd) {
        uint32_t scMagic = 0;
        if (!FFProcMemReadForTarget(target, scStart, &scMagic, sizeof(scMagic)) ||
            scMagic != 0x646c7964U) { // "dyld"
            scStart = 0;
            scEnd = 0;
        }
    }

    uint64_t *l1Buf = calloc(2048, sizeof(uint64_t));
    uint64_t *l2Buf = calloc(2048, sizeof(uint64_t));
    if (!l1Buf || !l2Buf) {
        free(l1Buf);
        free(l2Buf);
        return NO;
    }

    const uint32_t l0Max = (gMem.vaBits == 42) ? 64 : 8;
    for (uint32_t l0 = 0; l0 < l0Max && (!*ioUfBase || !*ioMetaAddr); ++l0) {
        uint64_t l0Pte = 0;
        if (!FFKRead64(target->pmapRootVA + (uint64_t)l0 * 8ULL, &l0Pte)) continue;
        if ((l0Pte & 3ULL) != 3ULL) continue;

        uint64_t l1TableVA = 0;
        if (!FFMapPhysicalPage(l0Pte & kFFTableMask, &l1TableVA)) continue;
        if (krw_kreadbuf(l1TableVA, l1Buf, 2048 * sizeof(uint64_t)) != KRWStatusOK) continue;

        uint32_t startL1 = (l0 == 0) ? 128 : 0; // >= 0x100000000 (skip __PAGEZERO)
        for (uint32_t j = startL1; j < 2048 && (!*ioUfBase || !*ioMetaAddr); ++j) {
            uint64_t l1Pte = l1Buf[j];
            uint64_t l1Type = l1Pte & 3ULL;
            if ((l1Type & 1ULL) == 0) continue;

            uint64_t l1Base = ((uint64_t)l0 << 36) | ((uint64_t)j << 25);
            if (scEnd && l1Base >= scStart && (l1Base + 0x2000000ULL) <= scEnd) continue;

            if (l1Type == 1ULL) {
                uint64_t blockPA = l1Pte & kFFBlockMask;
                uint64_t kpage = 0;
                if (!FFMapPhysicalPage(blockPA, &kpage)) continue;
                uint32_t hdr2[2] = {0};
                if (krw_kreadbuf(kpage, hdr2, sizeof(hdr2)) == KRWStatusOK) {
                    if (!*ioUfBase && hdr2[0] == MH_MAGIC_64) {
                        if (FFCheckMachOIsUnityFramework(l1Base, ioUfSize, outUUID, ioHasUUID)) {
                            *ioUfBase = l1Base;
                        }
                    } else if (!*ioMetaAddr && hdr2[0] == 0xFAB11BAFU && hdr2[1] >= 24 && hdr2[1] <= 39) {
                        *ioMetaAddr = l1Base;
                        *ioMetaSize = 0x2000000ULL;
                    }
                }
                continue;
            }

            if (l1Type != 3ULL) continue;
            uint64_t l2TableVA = 0;
            if (!FFMapPhysicalPage(l1Pte & kFFTableMask, &l2TableVA)) continue;
            if (krw_kreadbuf(l2TableVA, l2Buf, 2048 * sizeof(uint64_t)) != KRWStatusOK) continue;

            uint32_t validPages = 0;
            for (uint32_t k = 0; k < 2048; ++k) {
                if ((l2Buf[k] & 3ULL) == 3ULL) validPages++;
            }
            BOOL nextL1Valid = (j + 1 < 2048 && (l1Buf[j + 1] & 1ULL) != 0);
            if (validPages < 8 && !nextL1Valid) continue;

            BOOL prevValid = NO;
            uint64_t prevPte = 0;
            for (uint32_t k = 0; k < 2048 && (!*ioUfBase || !*ioMetaAddr); ++k) {
                uint64_t pte = l2Buf[k];
                BOOL valid = ((pte & 3ULL) == 3ULL);
                if (!valid) {
                    prevValid = NO;
                    prevPte = 0;
                    continue;
                }
                // Check start of mapped run OR permission/UXN boundary (bit 54 UXN, bits 7:6 AP)
                BOOL boundary = !prevValid || (((pte ^ prevPte) & ((UINT64_C(1) << 54) | (UINT64_C(3) << 6))) != 0);
                prevValid = YES;
                prevPte = pte;
                if (!boundary) continue;

                uint64_t kpage = 0;
                if (!FFMapPhysicalPage(pte & kFFTableMask, &kpage)) continue;
                uint32_t hdr2[2] = {0};
                if (krw_kreadbuf(kpage, hdr2, sizeof(hdr2)) != KRWStatusOK) continue;

                uint64_t userVA = l1Base | ((uint64_t)k << 14);
                if (!*ioUfBase && hdr2[0] == MH_MAGIC_64) {
                    if (FFCheckMachOIsUnityFramework(userVA, ioUfSize, outUUID, ioHasUUID)) {
                        *ioUfBase = userVA;
                    }
                } else if (!*ioMetaAddr && hdr2[0] == 0xFAB11BAFU && hdr2[1] >= 24 && hdr2[1] <= 39) {
                    *ioMetaAddr = userVA;
                    *ioMetaSize = 0x2000000ULL;
                }
            }
        }
    }

    free(l1Buf);
    free(l2Buf);
    return (*ioUfBase != 0);
}

BOOL FFProcMemLocateGameModules(FFTargetProcessInfo *info, NSString **outError) {
    if (!gMem.hasTarget || !info) return NO;

    FFProcMemFlushTLB();
    uint64_t ufBase = gMem.target.unityFrameworkBase;
    uint64_t ufSize = gMem.target.unityFrameworkSize;
    uint8_t ufUUID[16] = {0};
    BOOL hasUUID = gMem.target.hasUUID;
    if (hasUUID) memcpy(ufUUID, gMem.target.unityFrameworkUUID, 16);
    uint64_t metaAddr = gMem.target.globalMetadataAddr;
    uint64_t metaSize = gMem.target.globalMetadataSize;

    // Re-validate cached UnityFramework mapping so a temporary launch mmap can never stick.
    // Avoid discarding a verified UF base if the clean Mach-O header page was temporarily evicted while backgrounded.
    if (ufBase) {
        uint64_t hdrPte = 0;
        BOOL hasHdrPTE = FFWalkPmapPTE(gMem.target.pmapRootVA, ufBase, &hdrPte);
        uint32_t hdrMagic = 0;
        BOOL readMagicOK = FFProcMemRead(ufBase, &hdrMagic, sizeof(hdrMagic));
        BOOL ufValid = readMagicOK
            ? ((hdrMagic == MH_MAGIC_64) && FFIsUserPageExecutable(&gMem.target, ufBase))
            : !hasHdrPTE;
        if (ufValid && metaAddr && ufSize > 0x1000000ULL &&
            metaAddr >= ufBase && metaAddr < ufBase + ufSize) {
            ufValid = NO;
        }
        if (!ufValid) {
            FFProcMemResetModules();
            ufBase = 0;
            ufSize = 0;
            hasUUID = NO;
            memset(ufUUID, 0, sizeof(ufUUID));
            metaAddr = 0;
            metaSize = 0;
        }
    }

    if (ufBase && metaAddr) {
        *info = gMem.target;
        return YES;
    }

    // 1. Try vm_map linked list if validated cleanly on self_task
    if (gMem.hasVMELayout) {
        uint64_t headSentinel = gMem.target.vmMap + (gMem.mapHdrLinkNextOffset - 8);
        uint64_t cur = 0;
        if (FFKReadPtr(gMem.target.vmMap + gMem.mapHdrLinkNextOffset, &cur)) {
            for (uint32_t i = 0; i < 8192 && cur && cur != headSentinel; ++i) {
                uint64_t start = 0, end = 0, next = 0;
                if (!FFKRead64(cur + gMem.vmeStartOffset, &start) ||
                    !FFKRead64(cur + gMem.vmeEndOffset, &end) ||
                    !FFKReadPtr(cur + gMem.vmeNextOffset, &next)) break;
                uint64_t span = end > start ? (end - start) : 0;

                if (!ufBase && span >= 0x800000ULL && span <= 0x20000000ULL) {
                    uint32_t magic = FFProcReadU32(start);
                    if (magic == MH_MAGIC_64) {
                        if (FFCheckMachOIsUnityFramework(start, &ufSize, ufUUID, &hasUUID)) {
                            ufBase = start;
                        }
                    }
                }
                if (!metaAddr && span >= 0x800000ULL && span <= 0x0A000000ULL) {
                    uint32_t magic = FFProcReadU32(start);
                    if (magic == 0xFAB11BAFU) {
                        uint32_t ver = FFProcReadU32(start + 4);
                        if (ver >= 24 && ver <= 39) {
                            metaAddr = start;
                            metaSize = span;
                        }
                    }
                }
                if (ufBase && metaAddr) break;
                if (next == cur) break;
                cur = next;
            }
        }
    }

    // 2. Fallback / completion via direct hardware pmap walk (works across all XNU vm_map layouts)
    if (!ufBase || !metaAddr) {
        FFScanPmapForGameModules(&gMem.target, &ufBase, &ufSize, ufUUID, &hasUUID, &metaAddr, &metaSize);
    }

    // Re-check for overlapping launch mapping after scan (e.g. metadata mapped inside stale ufBase range)
    if (ufBase && metaAddr && ufSize > 0x1000000ULL &&
        metaAddr >= ufBase && metaAddr < ufBase + ufSize) {
        FFProcMemResetModules();
        ufBase = 0;
        ufSize = 0;
        hasUUID = NO;
        memset(ufUUID, 0, sizeof(ufUUID));
        FFScanPmapForGameModules(&gMem.target, &ufBase, &ufSize, ufUUID, &hasUUID, &metaAddr, &metaSize);
    }

    if (!ufBase) {
        if (outError) {
            *outError = [NSString stringWithFormat:@"Chưa thấy UnityFramework (vme=%d, meta=%#llx)",
                         gMem.hasVMELayout ? 1 : 0, metaAddr];
        }
        return NO;
    }
    gMem.target.unityFrameworkBase = ufBase;
    gMem.target.unityFrameworkSize = ufSize;
    gMem.target.hasUUID = hasUUID;
    if (hasUUID) memcpy(gMem.target.unityFrameworkUUID, ufUUID, 16);
    gMem.target.globalMetadataAddr = metaAddr;
    gMem.target.globalMetadataSize = metaSize;
    *info = gMem.target;
    return YES;
}

pid_t FFProcMemCurrentPID(void) {
    return gMem.target.pid;
}
