#import <Foundation/Foundation.h>
#import <stdint.h>
#import <sys/types.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    pid_t pid;
    uint64_t proc;
    uint64_t task;
    uint64_t vmMap;
    uint64_t pmap;
    uint64_t pmapRootVA;
    uint64_t pmapRootPA;
    uint64_t unityFrameworkBase;
    uint64_t unityFrameworkSize;
    uint8_t unityFrameworkUUID[16];
    BOOL hasUUID;
    uint64_t globalMetadataAddr;
    uint64_t globalMetadataSize;
} FFTargetProcessInfo;

typedef NS_ENUM(int, FFMemReadStatus) {
    FFMemReadOK = 0,
    FFMemReadErrVA = 1,
    FFMemReadErrKRW = 2,
    FFMemReadErrPTENotResident = 3,
    FFMemReadErrPAPT = 4,
};

/// Initializes the external kernel memory reader (probes vm_map & physical aperture on self).
BOOL FFProcMemInit(NSString * _Nullable * _Nullable outError);

/// Resets cached target process and page-table translations.
void FFProcMemInvalidateTarget(void);

/// Returns the PID currently attached in the memory reader (or 0 if invalidated/unattached).
pid_t FFProcMemCurrentPID(void);

/// Resets only cached game module addresses (UnityFramework & global-metadata) while keeping PID/pmap attached.
void FFProcMemResetModules(void);

/// Flushes cached user->kernel 16KB page translations so remapped/recycled heap pages are re-walked.
void FFProcMemFlushTLB(void);

/// Diagnoses page-table translation failure reason (non-resident/compressed PTE vs KRW vs PAPT).
FFMemReadStatus FFProcMemDiagnoseVA(uint64_t userVA,
                                    uint64_t * _Nullable outPTE,
                                    uint32_t * _Nullable outLevel);

/// Reads a 64-bit pointer/value from target memory and reports detailed failure cause when NO.
BOOL FFProcMemReadU64Status(uint64_t userVA,
                            uint64_t *outValue,
                            FFMemReadStatus * _Nullable outStatus,
                            uint64_t * _Nullable outPTE);

/// Formats a compact diagnostic string for a failed `FFMemReadStatus` / PTE pair.
NSString *FFMemReadStatusDescription(FFMemReadStatus status, uint64_t pte);

/// Attaches (read-only via kernel pmap) to a running process by name or bundle executable.
BOOL FFProcMemAttachByNames(NSArray<NSString *> *names,
                            FFTargetProcessInfo *outInfo,
                            NSString * _Nullable * _Nullable outError);

/// Attaches a separate `FFTargetProcessInfo` handle without mutating the primary attached target.
BOOL FFProcMemAttachHandle(NSArray<NSString *> *names,
                           FFTargetProcessInfo *outInfo,
                           NSString * _Nullable * _Nullable outError);

/// Finds Mach-O (UnityFramework) and IL2CPP metadata (0xFAB11BAF) inside the attached process's vm_map.
BOOL FFProcMemLocateGameModules(FFTargetProcessInfo *info,
                                NSString * _Nullable * _Nullable outError);

/// Translates a target userland virtual address to a kernel physmap alias address (cached per 16KB page).
BOOL FFProcMemTranslateVA(uint64_t userVA, uint64_t *outKernelVA);

/// Reads `size` bytes from target process virtual address `userVA` (safe across 16KB page boundaries).
BOOL FFProcMemRead(uint64_t userVA, void *output, size_t size);

/// Writes `size` bytes to writable target process virtual memory `userVA` (only used when user enables FOV slider).
BOOL FFProcMemWrite(uint64_t userVA, const void *input, size_t size);
BOOL FFProcMemWriteNoReadback(uint64_t userVA, const void *input, size_t size);

/// Target-scoped read/write helpers for simultaneous secondary process access (e.g. SpringBoard overlay buffers).
BOOL FFProcMemReadForTarget(const FFTargetProcessInfo *target, uint64_t userVA, void *output, size_t size);
BOOL FFProcMemWriteForTarget(const FFTargetProcessInfo *target, uint64_t userVA, const void *input, size_t size);
BOOL FFProcMemWriteNoReadbackForTarget(const FFTargetProcessInfo *target, uint64_t userVA, const void *input, size_t size);
uint64_t FFProcReadU64ForTarget(const FFTargetProcessInfo *target, uint64_t userVA);
float FFProcReadF32ForTarget(const FFTargetProcessInfo *target, uint64_t userVA);

/// Typed fast read helpers.
uint64_t FFProcReadU64(uint64_t userVA);
uint32_t FFProcReadU32(uint64_t userVA);
int32_t FFProcReadS32(uint64_t userVA);
float FFProcReadF32(uint64_t userVA);
uint8_t FFProcReadU8(uint64_t userVA);
uint16_t FFProcReadU16(uint64_t userVA);

/// Reads an IL2CPP System.String (length at +0x10, UTF-16 chars at +0x14) from target process.
NSString * _Nullable FFProcReadIL2CPPString(uint64_t strObjVA, NSUInteger maxChars);

/// Reads a NUL-terminated C string from target memory (1-byte aligned, TBI-stripped, stops at '\0' without faulting trailing pages).
BOOL FFProcReadCStringForTarget(const FFTargetProcessInfo *target, uint64_t userVA, char *outBuf, size_t maxBytes);
BOOL FFProcReadCString(uint64_t userVA, char *outBuf, size_t maxBytes);

NS_ASSUME_NONNULL_END
