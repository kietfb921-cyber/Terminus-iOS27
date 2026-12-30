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
#import <unistd.h>

static const uint64_t kFFPageSize = 0x4000ULL;
static const uint64_t kFFPageMask = 0x3fffULL;
static const uint64_t kFFTableMask = 0x0000ffffffffc000ULL;
static const uint64_t kFFBlockMask = 0x0000fffffe000000ULL;

typedef struct {
    uint64_t physicalStart;
    uint64_t virtualStart;
    uint32_t pageCount;
    BOOL valid;
} FFPAPTRange;

#define FF_PAPT_MAX 64
#define FF_TLB_SIZE 512

typedef struct {
    uint64_t userPage;
    uint64_t kernelPage;
    pid_t pid;
    uint32_t gen;
} FFTLBEntry;

static struct {
    BOOL initialized;
    uint32_t vaBits;
    uint64_t paptTable;
    uint32_t paptCount;
    FFPAPTRange ranges[FF_PAPT_MAX];

    uint32_t taskMapOffset;
    uint32_t mapPmapOffset;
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
            *outKernelPage = r->virtualStart + (physPage - r->physicalStart);
            return YES;
        }
    }
    return NO;
}

static BOOL FFWalkPmap(uint64_t rootVA, uint64_t userVA, uint64_t *outKernelVA) {
    if (!rootVA || !userVA) return NO;
    // Userland virtual addresses live below 40/48-bit split.
    uint64_t va = userVA & 0x0000ffffffffffffULL;
    if (va < 0x100000000ULL) return NO;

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
                // 32 MB L2 block descriptor on 16 KiB granule
                uint64_t blockPA = (pte & kFFBlockMask) + (va & 0x1ffffffULL);
                uint64_t kpage = 0;
                if (!FFMapPhysicalPage(blockPA & ~kFFPageMask, &kpage)) return NO;
                *outKernelVA = kpage + (va & kFFPageMask);
                return YES;
            }
            if (type != 3ULL) return NO;
            uint64_t nextPA = pte & kFFTableMask;
            if (!FFMapPhysicalPage(nextPA, &tableVA)) return NO;
        } else {
            if ((type & 1ULL) == 0) return NO;
            uint64_t pagePA = pte & kFFTableMask;
            uint64_t kpage = 0;
            if (!FFMapPhysicalPage(pagePA, &kpage)) return NO;
            *outKernelVA = kpage + (va & kFFPageMask);
            return YES;
        }
    }
    return NO;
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
        if (!pStart || (pStart & kFFPageMask) || !cnt || cnt > 0x100000 ||
            !FFIsMappingPtr(vStart, gMem.vaBits) || (vStart & kFFPageMask)) {
            gMem.ranges[i].valid = NO;
            continue;
        }
        gMem.ranges[i].physicalStart = pStart;
        gMem.ranges[i].virtualStart = vStart;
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

    // Now prove vm_map entry linked-list offsets on self_task->map using our main executable image header.
    uint64_t selfMap = 0;
    FFKReadPtr(layout->self_task + gMem.taskMapOffset, &selfMap);
    uint64_t selfMain = (uint64_t)(uintptr_t)_dyld_get_image_header(0);
    BOOL foundVME = NO;
    for (uint32_t hdrOff = 0x10; hdrOff <= 0x28 && !foundVME; hdrOff += 8) {
        uint64_t entry = 0;
        if (!FFKReadPtr(selfMap + hdrOff + 8, &entry)) continue; // links.next
        uint64_t sentinel = selfMap + hdrOff;
        uint64_t cur = entry;
        for (int step = 0; step < 512 && cur && cur != sentinel; ++step) {
            uint64_t start = 0, end = 0, next = 0;
            if (!FFKRead64(cur + 0x10, &start) ||
                !FFKRead64(cur + 0x18, &end) ||
                !FFKReadPtr(cur + 0x08, &next)) break;
            if (start <= selfMain && selfMain < end && end > start) {
                gMem.mapHdrLinkNextOffset = hdrOff + 8;
                gMem.vmeNextOffset = 0x08;
                gMem.vmeStartOffset = 0x10;
                gMem.vmeEndOffset = 0x18;
                foundVME = YES;
                break;
            }
            if (next == cur) break;
            cur = next;
        }
    }
    if (!foundVME) {
        // Fallback standard Darwin XNU offsets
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

static BOOL FFTranslateVAForTarget(const FFTargetProcessInfo *target,
                                   uint64_t userVA,
                                   uint64_t *outKernelVA) {
    if (!target || !target->pmapRootVA || !outKernelVA) return NO;
    if (userVA < 0x100000000ULL || userVA >= 0x0000800000000000ULL) return NO;
    uint64_t userPage = userVA & ~kFFPageMask;
    uint32_t slotIdx = (uint32_t)(((userPage >> 14) ^ (uint64_t)target->pid) & (FF_TLB_SIZE - 1));
    pthread_mutex_lock(&gFFMemLock);
    FFTLBEntry *e = &gMem.tlb[slotIdx];
    if (e->gen == gMem.tlbGen && e->pid == target->pid && e->userPage == userPage) {
        *outKernelVA = e->kernelPage + (userVA & kFFPageMask);
        pthread_mutex_unlock(&gFFMemLock);
        return YES;
    }
    uint32_t genSnap = gMem.tlbGen ? gMem.tlbGen : 1;
    pthread_mutex_unlock(&gFFMemLock);

    uint64_t kaddr = 0;
    if (!FFWalkPmap(target->pmapRootVA, userVA, &kaddr)) return NO;

    pthread_mutex_lock(&gFFMemLock);
    e = &gMem.tlb[slotIdx];
    e->userPage = userPage;
    e->kernelPage = kaddr & ~kFFPageMask;
    e->pid = target->pid;
    e->gen = genSnap;
    pthread_mutex_unlock(&gFFMemLock);
    *outKernelVA = kaddr;
    return YES;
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
            gMem.tlb[slotIdx].gen = 0;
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
        if (!FFTranslateVAForTarget(target, cursor, &kva)) return NO;
        size_t pageLeft = (size_t)(kFFPageSize - (cursor & kFFPageMask));
        size_t chunk = remaining < pageLeft ? remaining : pageLeft;
        if (krw_kwritebuf(kva, src, chunk) != KRWStatusOK) {
            return NO;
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

uint64_t FFProcReadU64(uint64_t userVA) {
    uint64_t v = 0;
    return FFProcMemRead(userVA, &v, sizeof(v)) ? v : 0;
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
    BOOL hasUUID = NO;
    if (FFProcMemRead(base + sizeof(hdr), cmds, hdr.sizeofcmds)) {
        uint32_t off = 0;
        for (uint32_t i = 0; i < hdr.ncmds && off + 8 <= hdr.sizeofcmds; ++i) {
            const struct load_command *lc = (const struct load_command *)(cmds + off);
            if (lc->cmdsize < 8 || off + lc->cmdsize > hdr.sizeofcmds) break;
            if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(struct segment_command_64)) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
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
        if (outSize) *outSize = maxEnd;
        if (outHasUUID) *outHasUUID = hasUUID;
        return YES;
    }
    return NO;
}

BOOL FFProcMemLocateGameModules(FFTargetProcessInfo *info, NSString **outError) {
    if (!gMem.hasTarget || !info) return NO;
    if (gMem.target.unityFrameworkBase && gMem.target.globalMetadataAddr) {
        *info = gMem.target;
        return YES;
    }

    uint64_t headSentinel = gMem.target.vmMap + (gMem.mapHdrLinkNextOffset - 8);
    uint64_t cur = 0;
    if (!FFKReadPtr(gMem.target.vmMap + gMem.mapHdrLinkNextOffset, &cur)) {
        if (outError) *outError = @"Failed to read target vm_map list";
        return NO;
    }

    uint64_t ufBase = 0, ufSize = 0;
    uint8_t ufUUID[16] = {0};
    BOOL hasUUID = NO;
    uint64_t metaAddr = 0, metaSize = 0;

    for (uint32_t i = 0; i < 8192 && cur && cur != headSentinel; ++i) {
        uint64_t start = 0, end = 0, next = 0;
        if (!FFKRead64(cur + gMem.vmeStartOffset, &start) ||
            !FFKRead64(cur + gMem.vmeEndOffset, &end) ||
            !FFKReadPtr(cur + gMem.vmeNextOffset, &next)) break;
        uint64_t span = end > start ? (end - start) : 0;

        // 1. Check Mach-O header for UnityFramework (__TEXT region is typically 32MB - 350MB)
        if (!ufBase && span >= 0x2000000ULL && span <= 0x20000000ULL) {
            uint32_t magic = FFProcReadU32(start);
            if (magic == MH_MAGIC_64) {
                if (FFCheckMachOIsUnityFramework(start, &ufSize, ufUUID, &hasUUID)) {
                    ufBase = start;
                }
            }
        }
        // 2. Check IL2CPP global-metadata.dat mapped region (16MB - 160MB starting with 0xFAB11BAF, version 24..39)
        if (!metaAddr && span >= 0x1000000ULL && span <= 0x0A000000ULL) {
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

    if (!ufBase) {
        if (outError) *outError = @"Chưa thấy UnityFramework trong RAM game";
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
