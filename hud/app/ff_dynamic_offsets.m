#import "ff_dynamic_offsets.h"
#import <mach-o/loader.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

static void FFLog(void (^logger)(NSString *), NSString *fmt, ...) {
    if (!logger) return;
    va_list ap;
    va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    logger(s);
}

void FFPopulateBaselineOffsets(FFGameOffsets *o) {
    memset(o, 0, sizeof(*o));
    o->valid = YES;
    o->fromDynamicResolver = NO;

    o->cameraManagerRVA = 0x0bfb8c38ULL;
    o->cameraManagerVecRVA = 0x0bece3b0ULL;
    o->instanceIdFlagRVA = 0x0bfb88e8ULL;
    o->instanceIdOpenHashRVA = 0x0bfb88e0ULL;
    o->instanceIdTreeRVA = 0x0bfb88d8ULL;
    o->cameraWorldToCamOffset = 0x80;
    o->cameraProjectionOffset = 0xc0;
    o->cameraFieldOfViewOffset = 0x180;
    o->cameraDirtyFlagsOffset = 0x514;
    o->transformDataOffset = 0x38;
    o->transformIndexOffset = 0x40;

    o->gameFacadeTypeInfoRVA = 0x0b9fb3c0ULL;
    o->matchGameTypeInfoRVA = 0x0b9ffef0ULL;
    o->baseGameTypeInfoRVA = 0x0b9f4378ULL;
    o->playerTypeInfoRVA = 0x0ba02268ULL;
    o->il2cppClassStaticFieldsOffset = 0xb8;
    o->il2cppClassNameOffset = 0x10;

    o->gameFacadeCurrentMatchGameOffset = 0x8;
    o->matchGameMatchOffset = 0x90;
    o->matchGameCamControllerOffset = 0xe0;
    o->matchGameReplicationEntitiesOffset = 0xc8;
    o->camControllerGameCameraOffset = 0x20;
    o->camControllerListOffset = 0x40;
    o->camControllerTypeIndexOffset = 0x48;
    o->camControllerFollowCamOffset = 0x58;
    o->camControllerCachedTransformOffset = 0x40;
    o->followCamFOVOffset = 0x84;

    o->matchLocalPlayerOffset = 0xd8;
    o->matchPlayerDictCount = 7;
    o->matchPlayerDictOffsets[0] = 0x128;      o->matchPlayerDictEntryStrides[0] = 0x28; o->matchPlayerDictValueOffsets[0] = 0x20;
    o->matchPlayerDictOffsets[1] = 0x130;      o->matchPlayerDictEntryStrides[1] = 0x28; o->matchPlayerDictValueOffsets[1] = 0x20;
    o->matchPlayerDictOffsets[2] = 0x140;      o->matchPlayerDictEntryStrides[2] = 0x28; o->matchPlayerDictValueOffsets[2] = 0x20;
    o->matchPlayerDictOffsets[3] = 0x148;      o->matchPlayerDictEntryStrides[3] = 0x28; o->matchPlayerDictValueOffsets[3] = 0x20;
    o->matchPlayerDictOffsets[4] = 0x150;      o->matchPlayerDictEntryStrides[4] = 0x28; o->matchPlayerDictValueOffsets[4] = 0x20;
    o->matchPlayerDictOffsets[5] = 0x5e8;      o->matchPlayerDictEntryStrides[5] = 0x28; o->matchPlayerDictValueOffsets[5] = 0x20;
    o->matchPlayerDictOffsets[6] = 0x5f0;      o->matchPlayerDictEntryStrides[6] = 0x28; o->matchPlayerDictValueOffsets[6] = 0x20;
    o->matchPlayerListCount = 3;
    o->matchPlayerListOffsets[0] = 0x158;
    o->matchPlayerListOffsets[1] = 0x160;
    o->matchPlayerListOffsets[2] = 0x580;

    o->playerPRIDataPoolOffset = 0x70;
    o->priDataPoolDatasOffset = 0x10;
    o->priDataValueOffset = 0x18;
    o->playerAttributesOffset = 0x7e8;
    o->playerAimAssistOffset = 0x6b8;
    o->camBaseSpringRecoilOffset = 0x48;
    o->camBaseShakeCtrlOffset = 0x50;
    o->attackableIsDeadOffset = 0x7c;
    o->playerIsReallyDeadOffset = 0xb04;
    o->playerNickNameOffset = 0x508;
    o->playerTeamIndexOffset = 0x4a8;
    o->playerUserIDOffset = 0x470;
    o->playerTeamByteOffset = 0x488;
    o->playerIsClientBotOffset = 0x518;
    o->playerIsSamoAIOffset = 0x519;
    o->playerIsHangUpBotOffset = 0xb9a;
    o->playerFrozenKnockDownOffset = 0xe8;
    o->playerKnockDownBleedGSOffset = 0x13c9;
    o->playerPhsxDataOffset = 0x2178;
    o->playerHeadTFOffset = 0x720;
    o->playerEnableUserControlOffset = 0x102d;
    o->playerIsAuxAimingOffset = 0x6d0;
    o->playerIsVisibleFlagOffset = 0xb78;
    o->playerIsLocalFlagOffset = 0x498;
    o->playerFollowCamOffset = 0x710;
    o->playerMainCamTransformOffset = 0x460;
    o->playerAimRotationOffset = 0x68c;
    o->playerAuxAimRotOffset = 0x6a8;
    o->playerPrevAimRotOffset = 0x1c84;
    o->playerCurrentAimRotOffset = 0x1c94;
    o->playerTargetAimRotOffset = 0x1ca4;
    o->playerAimLerpTimestampOffset = 0x1d00;
    o->playerAimLerpFlagOffset = 0x1d0d;
    o->playerSightCameraRotOffset = 0x6f0;
    o->gblbSightFlagOffset = 0x10;
    o->gblbHipFlagOffset = 0x11;
    o->gblbTargetPosOffset = 0x14;
    o->gblbDurationOffset = 0x30;
    o->gblbElapsedOffset = 0x34;
    o->playerUserControlHandlerOffset = 0x548;
    o->playerActiveUISightingWeaponOffset = 0x678;
    o->playerActiveWeaponOffset = 0x1970;
    o->playerItemMgrOffset = 0x7c0;
    o->uchRawDataCacheOffset = 0x28;
    o->uchCachedButtonsOffset = 0xd0;
    o->vbLastPressedFrameOffset = 0x1c;
    o->vbReleasedFrameOffset = 0x20;
    o->vbPressedOffset = 0x24;
    o->itemMgrMainItemOffset = 0xa0;
    o->itemMgrAltItemOffset = 0x130;
    o->itemMgrUseAltFlagOffset = 0x160;
    o->weaponStateMgrOffset = 0x90;
    o->weaponStateCurFiringOffset = 0x20;
    o->weaponIsSightingOffset = 0; // +0x748 is MEADKNHDOII trace flag, NOT ADS scope state
    o->playerIsFiringOffset = 0;
    o->playerLastFireTimeOffset = 0x19ec;
    o->playerAvatarManagerOffset = 0x7f0;
    o->avatarMgrRendererDictOffset = 0x120;
    o->avatarMgrVisibleOffset = 0x239;
    o->rendererVisibleByteOffset = 0x129;
    o->rendererVisibleBitMask = 0x10;
    o->rendererSceneHandleOffset = 0x168;
    o->followCamBackOffset = 0x80;
    o->followCamNeedUpdateOffset = 0xb1;
    o->followCamFovLerpOffset = 0x130;
    o->fovLerpActiveOffset = 0x10;
    o->fovLerpCurOffset = 0x14;
    o->fovLerpDestOffset = 0x18;
    o->fovLerpSpeedOffset = 0x1c;
    o->followCamRotationOffset = 0x150;

    o->transformNodeTransformOffset = 0x10;
    o->entityCachedTransformDictOffset = 0x48;

    o->boneOffsets[FFBoneHead] = 0xa98;
    o->boneOffsets[FFBoneNeck] = 0x25c0;
    o->boneOffsets[FFBoneSpine] = 0xa80;
    o->boneOffsets[FFBoneHips] = 0xaa0;
    o->boneOffsets[FFBoneLeftShoulder] = 0;
    o->boneOffsets[FFBoneRightShoulder] = 0;
    o->boneOffsets[FFBoneLeftUpperArm] = 0x2590;
    o->boneOffsets[FFBoneRightUpperArm] = 0x2598;
    o->boneOffsets[FFBoneLeftForeArm] = 0x7b0;
    o->boneOffsets[FFBoneRightForeArm] = 0x7a8;
    o->boneOffsets[FFBoneLeftHand] = 0x25b0;
    o->boneOffsets[FFBoneRightHand] = 0x25b8;
    o->boneOffsets[FFBoneLeftThigh] = 0x2580;
    o->boneOffsets[FFBoneRightThigh] = 0x2588;
    o->boneOffsets[FFBoneLeftFoot] = 0x25a0;
    o->boneOffsets[FFBoneRightFoot] = 0x25a8;
    o->boneOffsets[FFBoneRoot] = 0x748;
    o->spineChestOffset = 0xa88;

    // Eager Player::BNADPKBHBPA bone fields populated at avatar spawn/load
    o->eagerBoneOffsets[FFBoneHead] = 0x720;
    o->eagerBoneOffsets[FFBoneHips] = 0x728;
    o->eagerBoneOffsets[FFBoneNeck] = 0x730;
    o->eagerBoneOffsets[FFBoneRoot] = 0x748;
    o->eagerBoneOffsets[FFBoneLeftFoot] = 0x758;
    o->eagerBoneOffsets[FFBoneRightFoot] = 0x760;
    o->eagerBoneOffsets[FFBoneLeftUpperArm] = 0x788;
    o->eagerBoneOffsets[FFBoneRightUpperArm] = 0x790;
    o->eagerBoneOffsets[FFBoneRightHand] = 0x798;
    o->eagerBoneOffsets[FFBoneLeftHand] = 0x7a0;
    o->eagerBoneOffsets[FFBoneRightForeArm] = 0x7a8;
    o->eagerBoneOffsets[FFBoneLeftForeArm] = 0x7b0;

    o->playerBoneResolverOffset = 0x16b8;
    o->boneResolverDictOffset = 0x10;

    o->playerLastAimInfoOffset = 0xf18;
    o->playerLastUpdateAimingTimeOffset = 0xf14;
    o->playerAuxAimInfoOffset = 0xf20;
    o->playerLastAimAdjustedOffset = 0xf28;
    o->playerAimAdjustWaitFlagOffset = 0xf29;
    o->playerForceUpdateAimingFlagOffset = 0xf2a;
    o->playerLastAimTargetOffset = 0xf30;
    o->playerEAimAssistOffset = 0x6e0;
    o->playerHeadColliderOffset = 0x7b8;
    o->aimAssistHeuristicOffset = 0x18;
    o->heuristicTargetEntityOffset = 0x18;
    o->aimInfoGameObjOffset = 0x18;
    o->aimInfoColliderOffset = 0x20;
    o->aimInfoPointOffset = 0x28;
    o->aimInfoNormalOffset = 0x34;
    o->aimInfoTraceVecOffset = 0x40;
    o->aimInfoStartPosOffset = 0x4c;
    o->aimInfoHitPartOffset = 0x58;
    o->aimInfoDistanceOffset = 0x5c;
    o->weaponMmekOffset = 0x80;
    o->mmekAimInfoOffset = 0x28;
    o->mmekOriginOffset = 0x40;
    o->weaponGunFeelOffset = 0x328;
    o->springPosMagOffset = 0x1c;
    o->springPosActiveOffset = 0x28;
    o->springOscActiveOffset = 0x30;
    o->springOscVecOffset = 0x3c;
    o->springRotActiveOffset = 0x55;
    o->springRotAngleOffset = 0x58;
    o->springRotVelOffset = 0x60;
    o->shakeCtrlActiveOffset = 0x3c;
    o->shakeCtrlCurOffset = 0x30;

    o->iceWallLevelIceWallOffset = 0x90;
    o->levelIceWallPosOffset = 0x1ec;
    o->levelIceWallRotOffset = 0x1f8;
    o->levelIceWallOwnerOffset = 0x1a0;

    o->weaponStateObjOffset = 0x90;
    o->weaponStateIsFiringOffset = 0x20;
    o->weaponSubStatOffset = 0x848;
    o->weaponHitInfoOffset = 0x878;
    o->bmpiUseLastAimOffset = 0x880;
    o->weaponTssFireIntervalOffset = 0x330;
    o->weaponTssScatterOffset = 0x4c8;
    o->weaponSubStatFloatOffsets[0] = 0x34;
    o->weaponSubStatFloatCount = 1;
    o->odcgFloatOffset = 0;
    o->weaponSubStatScatterCount = 0;
    o->playerRecoilTimer1Offset = 0x113c;
    o->playerRecoilTimer2Offset = 0x114c;

    o->attrIsAmmoFreeOffset = 0x194;
    o->attrReloadNoConsumeOffset = 0x110;
    o->attrShootNoReloadOffset = 0x111;
    o->attrReloadScaleOffset = 0x17c;
    o->reloadScaleIsFdiv = 0; // Must probe GetReloadScale / OnWeaponReloadStarted live in __TEXT
    o->gameVarFireIntervalLowerBound = 0.72f;
    o->gameVarTakeDmgFireIntervalCheck = 0.80f;
    o->gameVarDefTiRVA = 0xb9fb470ULL;
    o->weaponCurAmmoOffset = 0x4a8;
    o->weaponAimVtableOffset = 0xd88;
    o->weaponScatterVtableOffset = 0xfa8;
    o->mmekScatterVtableOff1 = 0x1e8;
    o->mmekScatterVtableOff2 = 0x278;
}

#pragma mark - Retry & Mach-O / ARM64 Decoding Helpers

static BOOL FFProcMemReadRetry(uint64_t addr, void *buf, size_t len) {
    if (FFProcMemRead(addr, buf, len)) return YES;
    FFProcMemFlushTLB();
    return FFProcMemRead(addr, buf, len);
}

static BOOL FFProcReadU64Retry(uint64_t addr, uint64_t *outVal) {
    uint64_t v = 0;
    if (!FFProcMemReadRetry(addr, &v, sizeof(v))) return NO;
    if (outVal) *outVal = v;
    return YES;
}

static BOOL FFProcReadU32Retry(uint64_t addr, uint32_t *outVal) {
    uint32_t v = 0;
    if (!FFProcMemReadRetry(addr, &v, sizeof(v))) return NO;
    if (outVal) *outVal = v;
    return YES;
}

typedef struct {
    uint64_t ufBase;
    uint64_t textStart, textEnd;
    uint64_t cstringStart, cstringEnd;
    uint64_t dataConstStart, dataConstEnd;
    uint64_t dataStart, dataEnd;
} FFMachORanges;

static BOOL FFParseMachORanges(uint64_t ufBase, FFMachORanges *r) {
    memset(r, 0, sizeof(*r));
    r->ufBase = ufBase;
    struct mach_header_64 hdr = {0};
    if (!FFProcMemReadRetry(ufBase, &hdr, sizeof(hdr)) || hdr.magic != MH_MAGIC_64) {
        return NO;
    }
    if (hdr.sizeofcmds == 0 || hdr.sizeofcmds > 65536) return NO;
    uint8_t *cmds = calloc(1, hdr.sizeofcmds);
    if (!cmds) return NO;
    BOOL ok = FFProcMemReadRetry(ufBase + sizeof(hdr), cmds, hdr.sizeofcmds);
    if (!ok) {
        // Fallback: read load commands in 4KB page-safe slices if a tail page isn't faulted yet
        ok = YES;
        for (uint32_t chunk = 0; chunk < hdr.sizeofcmds; chunk += 0x1000U) {
            size_t len = MIN((size_t)0x1000U, (size_t)(hdr.sizeofcmds - chunk));
            if (!FFProcMemReadRetry(ufBase + sizeof(hdr) + chunk, cmds + chunk, len)) {
                ok = (chunk >= 0x1000U); // keep initial segment commands if present
                break;
            }
        }
    }
    if (ok) {
        uint64_t slide = ufBase;
        uint32_t off = 0;
        for (uint32_t i = 0; i < hdr.ncmds && off + 8 <= hdr.sizeofcmds; ++i) {
            const struct load_command *lc = (const struct load_command *)(cmds + off);
            if (lc->cmdsize < 8 || off + lc->cmdsize > hdr.sizeofcmds) break;
            if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(struct segment_command_64)) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
                if (strcmp(seg->segname, "__TEXT") == 0) {
                    slide = ufBase - seg->vmaddr;
                    break;
                }
            }
            off += lc->cmdsize;
        }
        off = 0;
        for (uint32_t i = 0; i < hdr.ncmds && off + 8 <= hdr.sizeofcmds; ++i) {
            const struct load_command *lc = (const struct load_command *)(cmds + off);
            if (lc->cmdsize < 8 || off + lc->cmdsize > hdr.sizeofcmds) break;
            if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(struct segment_command_64)) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
                const struct section_64 *secs = (const struct section_64 *)(cmds + off + sizeof(*seg));
                if (strcmp(seg->segname, "__TEXT") == 0) {
                    for (uint32_t s = 0; s < seg->nsects; ++s) {
                        if (strncmp(secs[s].sectname, "__text", 16) == 0) {
                            r->textStart = slide + secs[s].addr;
                            r->textEnd = r->textStart + secs[s].size;
                        } else if (strncmp(secs[s].sectname, "__cstring", 16) == 0) {
                            r->cstringStart = slide + secs[s].addr;
                            r->cstringEnd = r->cstringStart + secs[s].size;
                        }
                    }
                } else if (strcmp(seg->segname, "__DATA_CONST") == 0) {
                    r->dataConstStart = slide + seg->vmaddr;
                    r->dataConstEnd = r->dataConstStart + seg->vmsize;
                } else if (strcmp(seg->segname, "__DATA") == 0) {
                    r->dataStart = slide + seg->vmaddr;
                    r->dataEnd = r->dataStart + seg->vmsize;
                }
            }
            off += lc->cmdsize;
        }
    }
    free(cmds);
    return r->textEnd > r->textStart && r->cstringEnd > r->cstringStart;
}

static uint64_t FFFindCStringInRange(uint64_t start, uint64_t end, const char *needle) {
    size_t nlen = strlen(needle) + 1; // include NUL
    if (nlen > 256 || start >= end) return 0;
    const size_t pageSz = 0x4000;
    uint8_t *buf = malloc(pageSz + 256);
    if (!buf) return 0;
    uint64_t result = 0;
    uint64_t prevPageEnd = 0;
    size_t overlap = 0;

    uint64_t page = start & ~((uint64_t)pageSz - 1ULL);
    for (; page < end; page += pageSz) {
        uint64_t sliceStart = MAX(start, page);
        uint64_t sliceEnd = MIN(end, page + pageSz);
        size_t toRead = (size_t)(sliceEnd - sliceStart);
        if (toRead == 0) continue;

        if (prevPageEnd != sliceStart) overlap = 0;
        if (!FFProcMemReadRetry(sliceStart, buf + overlap, toRead)) {
            overlap = 0;
            prevPageEnd = 0;
            continue;
        }
        size_t total = overlap + toRead;
        uint64_t baseAddr = sliceStart - overlap;
        for (size_t i = 0; i + nlen <= total; ++i) {
            if (buf[i] == (uint8_t)needle[0] && memcmp(buf + i, needle, nlen) == 0) {
                if (i == 0 || buf[i - 1] == 0) {
                    result = baseAddr + i;
                    break;
                }
            }
        }
        if (result) break;
        overlap = MIN((size_t)256, total);
        if (overlap > 0) {
            memmove(buf, buf + total - overlap, overlap);
        }
        prevPageEnd = sliceEnd;
    }
    free(buf);
    return result;
}

static uint64_t FFFindU64InRange(uint64_t start, uint64_t end, uint64_t val, uint64_t align) {
    const size_t pageSz = 0x4000;
    uint8_t *buf = malloc(pageSz);
    if (!buf) return 0;
    uint64_t found = 0;
    uint64_t page = start & ~((uint64_t)pageSz - 1ULL);
    for (; page < end; page += pageSz) {
        uint64_t sliceStart = MAX(start, page);
        uint64_t sliceEnd = MIN(end, page + pageSz);
        if (sliceEnd < sliceStart + 8) continue;
        size_t toRead = (size_t)(sliceEnd - sliceStart);
        if (!FFProcMemReadRetry(sliceStart, buf, toRead)) continue;
        for (size_t i = 0; i + 8 <= toRead; i += (size_t)align) {
            uint64_t v = 0;
            memcpy(&v, buf + i, 8);
            if (v == val) {
                found = sliceStart + i;
                break;
            }
        }
        if (found) break;
    }
    free(buf);
    return found;
}

static BOOL FFDecodeADRPAdd(uint64_t pc, uint32_t i1, uint32_t i2, uint64_t *outAddr, uint32_t *outReg) {
    if ((i1 & 0x9f000000U) != 0x90000000U) return NO;
    uint32_t rd = i1 & 0x1fU;
    uint64_t immlo = (i1 >> 29) & 3ULL;
    uint64_t immhi = (i1 >> 5) & 0x7ffffULL;
    int64_t imm = (int64_t)(((immhi << 2) | immlo) << 12);
    if (imm & (1LL << 32)) imm -= (1LL << 33);
    uint64_t page = (pc & ~0xfffULL) + (uint64_t)imm;
    if ((i2 & 0xffc00000U) == 0x91000000U && ((i2 >> 5) & 0x1fU) == rd) {
        uint64_t imm12 = (i2 >> 10) & 0xfffULL;
        if ((i2 >> 22) & 1U) imm12 <<= 12;
        if (outAddr) *outAddr = page + imm12;
        if (outReg) *outReg = i2 & 0x1fU;
        return YES;
    }
    return NO;
}

static BOOL FFDecodeADRPLdr(uint64_t pc, uint32_t i1, uint32_t i2, uint64_t *outAddr, uint32_t *outReg) {
    if ((i1 & 0x9f000000U) != 0x90000000U) return NO;
    uint32_t rd = i1 & 0x1fU;
    uint64_t immlo = (i1 >> 29) & 3ULL;
    uint64_t immhi = (i1 >> 5) & 0x7ffffULL;
    int64_t imm = (int64_t)(((immhi << 2) | immlo) << 12);
    if (imm & (1LL << 32)) imm -= (1LL << 33);
    uint64_t page = (pc & ~0xfffULL) + (uint64_t)imm;
    if ((i2 & 0xffc00000U) == 0xf9400000U && ((i2 >> 5) & 0x1fU) == rd) {
        uint64_t imm12 = ((i2 >> 10) & 0xfffULL) * 8ULL;
        if (outAddr) *outAddr = page + imm12;
        if (outReg) *outReg = i2 & 0x1fU;
        return YES;
    }
    return NO;
}

static BOOL FFDecodeBL(uint64_t pc, uint32_t insn, uint64_t *outTarget) {
    uint32_t op = insn & 0xfc000000U;
    if (op != 0x94000000U && op != 0x14000000U) return NO;
    int64_t imm26 = (int64_t)(insn & 0x3ffffffU);
    if (imm26 & (1LL << 25)) imm26 -= (1LL << 26);
    if (outTarget) *outTarget = pc + (uint64_t)(imm26 * 4LL);
    return YES;
}

static void FFAddUniqueU32Local(uint32_t *arr, int *ioCnt, int maxCnt, uint32_t val) {
    if (val < 0x10 || val >= 0x4000 || *ioCnt >= maxCnt) return;
    for (int i = 0; i < *ioCnt; ++i) {
        if (arr[i] == val) return;
    }
    arr[(*ioCnt)++] = val;
}

typedef struct {
    uint32_t parentOff; // 0 = direct [this + fieldOff], >0 = 1-level child [*(this + parentOff) + fieldOff]
    uint32_t fieldOff;
    BOOL fromFloatReg;
} FFFloatHit;

typedef struct {
    uint32_t thisMask;
    uint32_t regBaseOff[32];
    uint32_t childMask;
    uint32_t regChildOff[32];
    uint32_t regChildBaseOff[32];
    uint32_t gprValidMask;
    uint32_t gprParentOff[32];
    uint32_t gprFieldOff[32];
} FFArm64RegState;

static void FFAddUniqueFloatHit(FFFloatHit *arr,
                                int *ioCnt,
                                int maxCnt,
                                uint32_t parentOff,
                                uint32_t fieldOff,
                                BOOL fromFloatReg) {
    if (fieldOff < 0x10 || fieldOff >= 0x4000 || !ioCnt) return;
    for (int i = 0; i < *ioCnt; ++i) {
        if (arr[i].parentOff == parentOff && arr[i].fieldOff == fieldOff) {
            if (fromFloatReg) arr[i].fromFloatReg = YES;
            return;
        }
    }
    if (*ioCnt >= maxCnt) return;
    arr[(*ioCnt)++] = (FFFloatHit){parentOff, fieldOff, fromFloatReg};
}

static uint32_t FFExtractGetterFieldOffset(uint64_t fnAddr, BOOL isByte, BOOL expectPointer);

static int FFExtractMethodFloatHitsImplDepthEx(uint64_t fnAddr,
                                               FFFloatHit *outHits,
                                               int maxHits,
                                               BOOL floatRegsOnly,
                                               BOOL includeStores,
                                               int depth) {
    if (!fnAddr || !outHits || maxHits <= 0 || depth > 2) return 0;
    uint32_t insns[240] = {0};
    if (!FFProcMemReadRetry(fnAddr, insns, 80 * sizeof(uint32_t))) return 0;
    (void)FFProcMemReadRetry(fnAddr + 80 * sizeof(uint32_t), insns + 80, 80 * sizeof(uint32_t));
    (void)FFProcMemReadRetry(fnAddr + 160 * sizeof(uint32_t), insns + 160, 80 * sizeof(uint32_t));

    int count = 0;
    int maxBranchIdx = 0;
    FFArm64RegState st;
    memset(&st, 0, sizeof(st));
    st.thisMask = (1U << 0); // x0 = this

    struct {
        int tgt;
        FFArm64RegState state;
    } branchSaves[24];
    int branchSaveCount = 0;
    BOOL blockDead = NO;

    for (int i = 0; i < 240 && count < maxHits; ++i) {
        for (int b = 0; b < branchSaveCount; ++b) {
            if (branchSaves[b].tgt == i) {
                if (blockDead) {
                    st = branchSaves[b].state;
                    blockDead = NO;
                } else {
                    const FFArm64RegState *sv = &branchSaves[b].state;
                    for (int r = 0; r < 31; ++r) {
                        uint32_t bit = (1U << r);
                        if (!(st.thisMask & bit) && !(st.childMask & bit)) {
                            if (sv->thisMask & bit) {
                                st.thisMask |= bit;
                                st.regBaseOff[r] = sv->regBaseOff[r];
                            } else if (sv->childMask & bit) {
                                st.childMask |= bit;
                                st.regChildOff[r] = sv->regChildOff[r];
                                st.regChildBaseOff[r] = sv->regChildBaseOff[r];
                            }
                        }
                        if (!(st.gprValidMask & bit) && (sv->gprValidMask & bit)) {
                            st.gprValidMask |= bit;
                            st.gprParentOff[r] = sv->gprParentOff[r];
                            st.gprFieldOff[r] = sv->gprFieldOff[r];
                        }
                    }
                }
            }
        }
        if (blockDead) {
            if (i > maxBranchIdx) break;
            continue;
        }

        uint32_t ins = insns[i];
        if (ins == 0) {
            if (i > maxBranchIdx) break;
            blockDead = YES;
            continue;
        }
        // ret: stop once past all observed intra-function forward branch targets
        if (ins == 0xd65f03c0U) {
            if (i >= maxBranchIdx) break;
            blockDead = YES;
            continue;
        }
        // Stop if we entered another function's stack prologue after our branches finished
        if (i >= 4 && i > maxBranchIdx &&
            ((ins & 0xff8003ffU) == 0xd10003ffU || (ins & 0xffc07fffU) == 0xa9807bfdU)) {
            break;
        }
        // Track forward intra-function branches so early-return IFix/null guards restore register tracking cleanly
        if ((ins & 0xfc000000U) == 0x14000000U) {
            int32_t imm26 = (int32_t)(ins & 0x03ffffffU);
            if (imm26 & 0x02000000) imm26 -= 0x04000000;
            int tgt = i + imm26;
            if (imm26 > 0 && tgt < 240) {
                if (tgt > maxBranchIdx) maxBranchIdx = tgt;
                if (branchSaveCount < 24) {
                    branchSaves[branchSaveCount].tgt = tgt;
                    branchSaves[branchSaveCount].state = st;
                    branchSaveCount++;
                }
            }
            blockDead = YES;
            continue;
        }
        if ((ins & 0xff000010U) == 0x54000000U || (ins & 0x7e000000U) == 0x34000000U) {
            int32_t imm19 = (int32_t)((ins >> 5) & 0x7ffffU);
            if (imm19 & 0x40000) imm19 -= 0x80000;
            int tgt = i + imm19;
            if (imm19 > 0 && tgt < 240) {
                if (tgt > maxBranchIdx) maxBranchIdx = tgt;
                if (branchSaveCount < 24) {
                    branchSaves[branchSaveCount].tgt = tgt;
                    branchSaves[branchSaveCount].state = st;
                    branchSaveCount++;
                }
            }
            continue;
        }
        if ((ins & 0x7e000000U) == 0x36000000U) {
            int32_t imm14 = (int32_t)((ins >> 5) & 0x3fffU);
            if (imm14 & 0x2000) imm14 -= 0x4000;
            int tgt = i + imm14;
            if (imm14 > 0 && tgt < 240) {
                if (tgt > maxBranchIdx) maxBranchIdx = tgt;
                if (branchSaveCount < 24) {
                    branchSaves[branchSaveCount].tgt = tgt;
                    branchSaves[branchSaveCount].state = st;
                    branchSaveCount++;
                }
            }
            continue;
        }
        // mov xD, xM (ORR xD, xzr, xM => 0xaa0003e0)
        if ((ins & 0xffe0ffe0U) == 0xaa0003e0U) {
            uint32_t rd = ins & 0x1fU;
            uint32_t rm = (ins >> 16) & 0x1fU;
            if (rd < 31) {
                st.gprValidMask &= ~(1U << rd);
                if (rm < 31 && (st.thisMask & (1U << rm))) {
                    st.thisMask |= (1U << rd);
                    st.regBaseOff[rd] = st.regBaseOff[rm];
                    st.childMask &= ~(1U << rd);
                    st.regChildOff[rd] = 0;
                    st.regChildBaseOff[rd] = 0;
                } else if (rm < 31 && (st.childMask & (1U << rm))) {
                    st.childMask |= (1U << rd);
                    st.regChildOff[rd] = st.regChildOff[rm];
                    st.regChildBaseOff[rd] = st.regChildBaseOff[rm];
                    st.thisMask &= ~(1U << rd);
                    st.regBaseOff[rd] = 0;
                } else {
                    st.thisMask &= ~(1U << rd);
                    st.regBaseOff[rd] = 0;
                    st.childMask &= ~(1U << rd);
                    st.regChildOff[rd] = 0;
                    st.regChildBaseOff[rd] = 0;
                }
            }
            continue;
        }
        // mov wD, wM (ORR wD, wzr, wM => 0x2a0003e0)
        if ((ins & 0xffe0ffe0U) == 0x2a0003e0U) {
            uint32_t rd = ins & 0x1fU;
            uint32_t rm = (ins >> 16) & 0x1fU;
            if (rd < 31) {
                st.thisMask &= ~(1U << rd);
                st.regBaseOff[rd] = 0;
                st.childMask &= ~(1U << rd);
                st.regChildOff[rd] = 0;
                st.regChildBaseOff[rd] = 0;
                if (rm < 31 && (st.gprValidMask & (1U << rm))) {
                    st.gprValidMask |= (1U << rd);
                    st.gprParentOff[rd] = st.gprParentOff[rm];
                    st.gprFieldOff[rd] = st.gprFieldOff[rm];
                } else {
                    st.gprValidMask &= ~(1U << rd);
                }
            }
            continue;
        }
        // fmov sD, wN (0x1e270000) -> promotes GPR wN float move as a confirmed float hit
        if ((ins & 0xfffffc00U) == 0x1e270000U) {
            uint32_t rn = (ins >> 5) & 0x1fU;
            if (rn < 31 && (st.gprValidMask & (1U << rn))) {
                FFAddUniqueFloatHit(outHits, &count, maxHits,
                                    st.gprParentOff[rn], st.gprFieldOff[rn], YES);
            }
            continue;
        }
        // add xD, xN, #imm12 (, lsl #12)
        if ((ins & 0xff000000U) == 0x91000000U) {
            uint32_t rd = ins & 0x1fU;
            uint32_t rn = (ins >> 5) & 0x1fU;
            uint32_t sh = (ins >> 22) & 0x3U;
            uint32_t imm12 = (ins >> 10) & 0xfffU;
            if (rd < 31) {
                st.gprValidMask &= ~(1U << rd);
                if (rn < 31 && sh <= 1U && (st.thisMask & (1U << rn))) {
                    st.thisMask |= (1U << rd);
                    st.regBaseOff[rd] = st.regBaseOff[rn] + (imm12 << (sh ? 12U : 0U));
                    st.childMask &= ~(1U << rd);
                    st.regChildOff[rd] = 0;
                    st.regChildBaseOff[rd] = 0;
                } else if (rn < 31 && sh <= 1U && (st.childMask & (1U << rn))) {
                    st.childMask |= (1U << rd);
                    st.regChildOff[rd] = st.regChildOff[rn];
                    st.regChildBaseOff[rd] = st.regChildBaseOff[rn] + (imm12 << (sh ? 12U : 0U));
                    st.thisMask &= ~(1U << rd);
                    st.regBaseOff[rd] = 0;
                } else {
                    st.thisMask &= ~(1U << rd);
                    st.regBaseOff[rd] = 0;
                    st.childMask &= ~(1U << rd);
                    st.regChildOff[rd] = 0;
                    st.regChildBaseOff[rd] = 0;
                }
            }
            continue;
        }
        // BL callee inspection on `this` (`x0 == this`) or loaded child (`x0 == *(this + off)`), then update/clear x0..x18
        if ((ins & 0xfc000000U) == 0x94000000U) {
            uint64_t callee = 0;
            uint32_t retChildOff = 0;
            BOOL calleeOnThis = ((st.thisMask & 1U) && st.regBaseOff[0] == 0);
            if (FFDecodeBL(fnAddr + (uint64_t)i * 4ULL, ins, &callee) &&
                callee >= 0x100000000ULL && callee != fnAddr &&
                llabs((int64_t)callee - (int64_t)fnAddr) < 0x4000000LL) {
                if (depth < 2) {
                    if (calleeOnThis) {
                        FFFloatHit subHits[24];
                        int ns = FFExtractMethodFloatHitsImplDepthEx(callee, subHits, 24, floatRegsOnly, includeStores, depth + 1);
                        for (int sh = 0; sh < ns && count < maxHits; ++sh) {
                            FFAddUniqueFloatHit(outHits, &count, maxHits,
                                                subHits[sh].parentOff, subHits[sh].fieldOff,
                                                subHits[sh].fromFloatReg);
                        }
                        retChildOff = FFExtractGetterFieldOffset(callee, NO, YES);
                    } else if ((st.childMask & 1U) && st.regChildBaseOff[0] == 0 && st.regChildOff[0] >= 0x10) {
                        FFFloatHit subHits[24];
                        int ns = FFExtractMethodFloatHitsImplDepthEx(callee, subHits, 24, floatRegsOnly, includeStores, depth + 1);
                        for (int sh = 0; sh < ns && count < maxHits; ++sh) {
                            if (subHits[sh].parentOff == 0) {
                                FFAddUniqueFloatHit(outHits, &count, maxHits,
                                                    st.regChildOff[0], subHits[sh].fieldOff,
                                                    subHits[sh].fromFloatReg);
                            }
                        }
                    }
                } else if (calleeOnThis) {
                    retChildOff = FFExtractGetterFieldOffset(callee, NO, YES);
                }
            }
            st.thisMask &= ~0x0007ffffU;
            st.childMask &= ~0x0007ffffU;
            st.gprValidMask &= ~0x0007ffffU;
            for (int r = 0; r <= 18; ++r) {
                st.regBaseOff[r] = 0;
                st.regChildOff[r] = 0;
                st.regChildBaseOff[r] = 0;
                st.gprParentOff[r] = 0;
                st.gprFieldOff[r] = 0;
            }
            if (retChildOff >= 0x10 && retChildOff < 0x4000) {
                st.childMask |= 1U;
                st.regChildOff[0] = retChildOff;
                st.regChildBaseOff[0] = 0;
            }
            continue;
        }
        // adrp/adr or movn/movz/movk overwrite rd
        if ((ins & 0x1f000000U) == 0x10000000U || (ins & 0x1f800000U) == 0x12800000U) {
            uint32_t rd = ins & 0x1fU;
            if (rd < 31) {
                st.thisMask &= ~(1U << rd);
                st.regBaseOff[rd] = 0;
                st.childMask &= ~(1U << rd);
                st.regChildOff[rd] = 0;
                st.regChildBaseOff[rd] = 0;
                st.gprValidMask &= ~(1U << rd);
            }
            continue;
        }
        // ldr/str sN, [xBase, #imm12*4]
        if ((ins & 0xffc00000U) == 0xbd400000U || (ins & 0xffc00000U) == 0xbd000000U) {
            BOOL isLoad = ((ins & 0xffc00000U) == 0xbd400000U);
            uint32_t rn = (ins >> 5) & 0x1fU;
            if ((isLoad || includeStores) && rn < 31) {
                if (st.thisMask & (1U << rn)) {
                    uint32_t off = st.regBaseOff[rn] + ((ins >> 10) & 0xfffU) * 4U;
                    FFAddUniqueFloatHit(outHits, &count, maxHits, 0, off, YES);
                } else if (st.childMask & (1U << rn)) {
                    uint32_t off = st.regChildBaseOff[rn] + ((ins >> 10) & 0xfffU) * 4U;
                    FFAddUniqueFloatHit(outHits, &count, maxHits, st.regChildOff[rn], off, YES);
                }
            }
            continue;
        }
        // ldp/stp sA, sB, [xBase, #simm7*4] (opc=00, V=1, signed-offset)
        if ((ins & 0xffc00000U) == 0x2d400000U || (ins & 0xffc00000U) == 0x2d000000U) {
            BOOL isLoad = ((ins & 0xffc00000U) == 0x2d400000U);
            uint32_t rn = (ins >> 5) & 0x1fU;
            int32_t imm7 = (int32_t)((ins >> 15) & 0x7fU);
            if (imm7 & 0x40) imm7 -= 0x80;
            if ((isLoad || includeStores) && rn < 31 && imm7 >= 0) {
                if (st.thisMask & (1U << rn)) {
                    uint32_t off = st.regBaseOff[rn] + (uint32_t)imm7 * 4U;
                    FFAddUniqueFloatHit(outHits, &count, maxHits, 0, off, YES);
                    FFAddUniqueFloatHit(outHits, &count, maxHits, 0, off + 4U, YES);
                } else if (st.childMask & (1U << rn)) {
                    uint32_t off = st.regChildBaseOff[rn] + (uint32_t)imm7 * 4U;
                    FFAddUniqueFloatHit(outHits, &count, maxHits, st.regChildOff[rn], off, YES);
                    FFAddUniqueFloatHit(outHits, &count, maxHits, st.regChildOff[rn], off + 4U, YES);
                }
            }
            continue;
        }
        // ldur/stur sN, [xBase, #simm9]
        if ((ins & 0xffe00c00U) == 0xbc400000U || (ins & 0xffe00c00U) == 0xbc000000U) {
            BOOL isLoad = ((ins & 0xffe00c00U) == 0xbc400000U);
            uint32_t rn = (ins >> 5) & 0x1fU;
            int32_t simm9 = (int32_t)((ins >> 12) & 0x1ffU);
            if (simm9 & 0x100) simm9 -= 0x200;
            if ((isLoad || includeStores) && rn < 31) {
                if (st.thisMask & (1U << rn)) {
                    int64_t totalOff = (int64_t)st.regBaseOff[rn] + (int64_t)simm9;
                    if (totalOff >= 0x10 && totalOff < 0x4000) {
                        FFAddUniqueFloatHit(outHits, &count, maxHits, 0, (uint32_t)totalOff, YES);
                    }
                } else if (st.childMask & (1U << rn)) {
                    int64_t totalOff = (int64_t)st.regChildBaseOff[rn] + (int64_t)simm9;
                    if (totalOff >= 0x10 && totalOff < 0x4000) {
                        FFAddUniqueFloatHit(outHits, &count, maxHits, st.regChildOff[rn], (uint32_t)totalOff, YES);
                    }
                }
            }
            continue;
        }
        // ldr/str wN, [xBase, #imm12*4]
        if ((ins & 0xffc00000U) == 0xb9400000U || (ins & 0xffc00000U) == 0xb9000000U) {
            BOOL isLoad = ((ins & 0xffc00000U) == 0xb9400000U);
            uint32_t rt = ins & 0x1fU;
            uint32_t rn = (ins >> 5) & 0x1fU;
            uint32_t pOff = 0, fOff = 0;
            BOOL validSrc = NO;
            if (rn < 31) {
                if (st.thisMask & (1U << rn)) {
                    pOff = 0;
                    fOff = st.regBaseOff[rn] + ((ins >> 10) & 0xfffU) * 4U;
                    validSrc = YES;
                } else if (st.childMask & (1U << rn)) {
                    pOff = st.regChildOff[rn];
                    fOff = st.regChildBaseOff[rn] + ((ins >> 10) & 0xfffU) * 4U;
                    validSrc = YES;
                }
            }
            if (!floatRegsOnly && (isLoad || includeStores) && validSrc) {
                FFAddUniqueFloatHit(outHits, &count, maxHits, pOff, fOff, NO);
            }
            if (isLoad && rt < 31) {
                st.thisMask &= ~(1U << rt);
                st.regBaseOff[rt] = 0;
                st.childMask &= ~(1U << rt);
                st.regChildOff[rt] = 0;
                st.regChildBaseOff[rt] = 0;
                if (validSrc && fOff >= 0x10 && fOff < 0x4000) {
                    st.gprValidMask |= (1U << rt);
                    st.gprParentOff[rt] = pOff;
                    st.gprFieldOff[rt] = fOff;
                } else {
                    st.gprValidMask &= ~(1U << rt);
                }
            }
            continue;
        }
        // ldur/stur wN, [xBase, #simm9]
        if ((ins & 0xffe00c00U) == 0xb8400000U || (ins & 0xffe00c00U) == 0xb8000000U) {
            BOOL isLoad = ((ins & 0xffe00c00U) == 0xb8400000U);
            uint32_t rt = ins & 0x1fU;
            uint32_t rn = (ins >> 5) & 0x1fU;
            int32_t simm9 = (int32_t)((ins >> 12) & 0x1ffU);
            if (simm9 & 0x100) simm9 -= 0x200;
            uint32_t pOff = 0;
            int64_t fOff64 = 0;
            BOOL validSrc = NO;
            if (rn < 31) {
                if (st.thisMask & (1U << rn)) {
                    pOff = 0;
                    fOff64 = (int64_t)st.regBaseOff[rn] + (int64_t)simm9;
                    validSrc = (fOff64 >= 0x10 && fOff64 < 0x4000);
                } else if (st.childMask & (1U << rn)) {
                    pOff = st.regChildOff[rn];
                    fOff64 = (int64_t)st.regChildBaseOff[rn] + (int64_t)simm9;
                    validSrc = (fOff64 >= 0x10 && fOff64 < 0x4000);
                }
            }
            if (!floatRegsOnly && (isLoad || includeStores) && validSrc) {
                FFAddUniqueFloatHit(outHits, &count, maxHits, pOff, (uint32_t)fOff64, NO);
            }
            if (isLoad && rt < 31) {
                st.thisMask &= ~(1U << rt);
                st.regBaseOff[rt] = 0;
                st.childMask &= ~(1U << rt);
                st.regChildOff[rt] = 0;
                st.regChildBaseOff[rt] = 0;
                if (validSrc) {
                    st.gprValidMask |= (1U << rt);
                    st.gprParentOff[rt] = pOff;
                    st.gprFieldOff[rt] = (uint32_t)fOff64;
                } else {
                    st.gprValidMask &= ~(1U << rt);
                }
            }
            continue;
        }
        // ldp/stp wA, wB, [xBase, #simm7*4] (opc=00, V=0, signed-offset)
        if ((ins & 0xffc00000U) == 0x29400000U || (ins & 0xffc00000U) == 0x29000000U) {
            BOOL isLoad = ((ins & 0xffc00000U) == 0x29400000U);
            uint32_t rt = ins & 0x1fU;
            uint32_t rt2 = (ins >> 10) & 0x1fU;
            uint32_t rn = (ins >> 5) & 0x1fU;
            int32_t imm7 = (int32_t)((ins >> 15) & 0x7fU);
            if (imm7 & 0x40) imm7 -= 0x80;
            if (!floatRegsOnly && (isLoad || includeStores) && rn < 31 && imm7 >= 0) {
                if (st.thisMask & (1U << rn)) {
                    uint32_t off = st.regBaseOff[rn] + (uint32_t)imm7 * 4U;
                    FFAddUniqueFloatHit(outHits, &count, maxHits, 0, off, NO);
                    FFAddUniqueFloatHit(outHits, &count, maxHits, 0, off + 4U, NO);
                } else if (st.childMask & (1U << rn)) {
                    uint32_t off = st.regChildBaseOff[rn] + (uint32_t)imm7 * 4U;
                    FFAddUniqueFloatHit(outHits, &count, maxHits, st.regChildOff[rn], off, NO);
                    FFAddUniqueFloatHit(outHits, &count, maxHits, st.regChildOff[rn], off + 4U, NO);
                }
            }
            if (isLoad) {
                if (rt < 31) {
                    st.thisMask &= ~(1U << rt); st.regBaseOff[rt] = 0;
                    st.childMask &= ~(1U << rt); st.regChildOff[rt] = 0; st.regChildBaseOff[rt] = 0;
                    st.gprValidMask &= ~(1U << rt);
                }
                if (rt2 < 31) {
                    st.thisMask &= ~(1U << rt2); st.regBaseOff[rt2] = 0;
                    st.childMask &= ~(1U << rt2); st.regChildOff[rt2] = 0; st.regChildBaseOff[rt2] = 0;
                    st.gprValidMask &= ~(1U << rt2);
                }
            }
            continue;
        }
        // ldr xD, [xBase, #imm12*8] -> track 1-level child pointer dereference (e.g. subStat at +0x848)
        if ((ins & 0xffc00000U) == 0xf9400000U) {
            uint32_t rt = ins & 0x1fU;
            uint32_t rn = (ins >> 5) & 0x1fU;
            uint32_t cOff = 0;
            BOOL fromThis = (rn < 31 && (st.thisMask & (1U << rn)));
            if (fromThis) {
                cOff = st.regBaseOff[rn] + ((ins >> 10) & 0xfffU) * 8U;
            }
            if (rt < 31) {
                st.thisMask &= ~(1U << rt);
                st.regBaseOff[rt] = 0;
                st.gprValidMask &= ~(1U << rt);
                if (fromThis && cOff >= 0x10 && cOff < 0x4000) {
                    st.childMask |= (1U << rt);
                    st.regChildOff[rt] = cOff;
                    st.regChildBaseOff[rt] = 0;
                } else {
                    st.childMask &= ~(1U << rt);
                    st.regChildOff[rt] = 0;
                    st.regChildBaseOff[rt] = 0;
                }
            }
            continue;
        }
        // Any other general-purpose load clobbers rt (and rt2 for ldp)
        if ((ins & 0xffc00000U) == 0xb9800000U ||
            (ins & 0xffc00000U) == 0x39400000U || (ins & 0xffc00000U) == 0x79400000U ||
            (ins & 0xffe00c00U) == 0xf8400000U) {
            uint32_t rt = ins & 0x1fU;
            if (rt < 31) {
                st.thisMask &= ~(1U << rt);
                st.regBaseOff[rt] = 0;
                st.childMask &= ~(1U << rt);
                st.regChildOff[rt] = 0;
                st.regChildBaseOff[rt] = 0;
                st.gprValidMask &= ~(1U << rt);
            }
            continue;
        }
        if ((ins & 0x7e400000U) == 0x28400000U) {
            uint32_t rt = ins & 0x1fU;
            uint32_t rt2 = (ins >> 10) & 0x1fU;
            if (rt < 31) {
                st.thisMask &= ~(1U << rt); st.regBaseOff[rt] = 0;
                st.childMask &= ~(1U << rt); st.regChildOff[rt] = 0; st.regChildBaseOff[rt] = 0;
                st.gprValidMask &= ~(1U << rt);
            }
            if (rt2 < 31) {
                st.thisMask &= ~(1U << rt2); st.regBaseOff[rt2] = 0;
                st.childMask &= ~(1U << rt2); st.regChildOff[rt2] = 0; st.regChildBaseOff[rt2] = 0;
                st.gprValidMask &= ~(1U << rt2);
            }
            continue;
        }
    }
    return count;
}

static int FFExtractMethodFloatHitsFollowTailEx(uint64_t fnAddr,
                                                FFFloatHit *outHits,
                                                int maxHits,
                                                BOOL floatRegsOnly,
                                                BOOL includeStores) {
    int n = FFExtractMethodFloatHitsImplDepthEx(fnAddr, outHits, maxHits, floatRegsOnly, includeStores, 0);
    if (n > 0 || !fnAddr) return n;
    uint32_t insns[64] = {0};
    if (!FFProcMemReadRetry(fnAddr, insns, sizeof(insns))) return 0;
    for (int i = 0; i < 64; ++i) {
        uint32_t ins = insns[i];
        // Follow unconditional branch `b tgt` (tail call past up to 64-insn IFix stub or thunk)
        if ((ins & 0xfc000000U) == 0x14000000U) {
            int32_t imm26 = (int32_t)(ins & 0x03ffffffU);
            if (imm26 & 0x02000000) imm26 -= 0x04000000;
            if (imm26 >= 64 || imm26 < 0) {
                uint64_t tgt = (uint64_t)((int64_t)(fnAddr + (uint64_t)i * 4ULL) + (int64_t)imm26 * 4LL);
                if (tgt != fnAddr) {
                    int n2 = FFExtractMethodFloatHitsImplDepthEx(tgt, outHits, maxHits, floatRegsOnly, includeStores, 0);
                    if (n2 > 0) return n2;
                }
            }
        }
    }
    return 0;
}

static int FFExtractMethodFloatHitsFollowTail(uint64_t fnAddr, FFFloatHit *outHits, int maxHits, BOOL floatRegsOnly) {
    return FFExtractMethodFloatHitsFollowTailEx(fnAddr, outHits, maxHits, floatRegsOnly, NO);
}

static int FFExtractMethodFloatOffsetsFollowTailMode(uint64_t fnAddr, uint32_t *outOffs, int maxOut, BOOL floatRegsOnly) {
    if (!fnAddr || !outOffs || maxOut <= 0) return 0;
    FFFloatHit hits[32];
    int nh = FFExtractMethodFloatHitsFollowTail(fnAddr, hits, 32, floatRegsOnly);
    int cnt = 0;
    for (int i = 0; i < nh && cnt < maxOut; ++i) {
        if (hits[i].parentOff == 0) {
            FFAddUniqueU32Local(outOffs, &cnt, maxOut, hits[i].fieldOff);
        }
    }
    return cnt;
}

static int FFExtractMethodFloatOffsetsFollowTail(uint64_t fnAddr, uint32_t *outOffs, int maxOut) {
    return FFExtractMethodFloatOffsetsFollowTailMode(fnAddr, outOffs, maxOut, NO);
}

static void FFExtractPlayerRecoilTimerOffsets(uint64_t bjbcFn, uint32_t *outT1, uint32_t *outT2) {
    if (!bjbcFn) return;
    const size_t totalInsns = 1800; // 7200 bytes covers BJBCOCDJBON tail (+0x113c/+0x114c @ +0xe28)
    uint32_t *insns = calloc(totalInsns, sizeof(uint32_t));
    if (!insns) return;
    size_t readInsns = 0;
    for (size_t off = 0; off < totalInsns; off += 256) {
        size_t chunk = MIN((size_t)256, totalInsns - off);
        if (!FFProcMemReadRetry(bjbcFn + off * 4ULL, insns + off, chunk * sizeof(uint32_t))) {
            if (off == 0) { free(insns); return; }
            break;
        }
        readInsns = off + chunk;
    }
    uint32_t found[4] = {0};
    int foundCnt = 0;
    for (size_t i = 0; i < readInsns && foundCnt < 4; ++i) {
        uint32_t ins = insns[i];
        // ldr sN, [xBase, #imm12*4]
        if ((ins & 0xffc00000U) == 0xbd400000U) {
            uint32_t rn = (ins >> 5) & 0x1fU;
            uint32_t offS = ((ins >> 10) & 0xfffU) * 4U;
            if (offS >= 0x900 && offS < 0x2200 && (offS & 7U) == 4U) {
                uint32_t wantOffD = offS + 4U;
                for (size_t j = i + 1; j < readInsns && j <= i + 48; ++j) {
                    uint32_t ins2 = insns[j];
                    // ldr dM, [xBase, #imm12*8]
                    if ((ins2 & 0xffc00000U) == 0xfd400000U && ((ins2 >> 5) & 0x1fU) == rn) {
                        uint32_t offD = ((ins2 >> 10) & 0xfffU) * 8U;
                        if (offD == wantOffD) {
                            BOOL dup = NO;
                            for (int k = 0; k < foundCnt; ++k) if (found[k] == offS) dup = YES;
                            if (!dup) found[foundCnt++] = offS;
                            break;
                        }
                    }
                }
            }
        }
    }
    free(insns);
    if (foundCnt >= 1 && outT1) *outT1 = found[0];
    if (foundCnt >= 2 && outT2) *outT2 = found[1];
}

/// Scans a Getter RVA for `ldr xN, [xThis, #imm]` or `ldrb wN, [xThis, #imm]` after any IFix prologue.
static uint32_t FFExtractGetterFieldOffset(uint64_t fnAddr, BOOL isByte, BOOL expectPointer) {
    if (!fnAddr) return 0;
    uint32_t insns[160] = {0};
    if (!FFProcMemReadRetry(fnAddr, insns, 80 * sizeof(uint32_t))) return 0;
    (void)FFProcMemReadRetry(fnAddr + 80 * sizeof(uint32_t), insns + 80, 80 * sizeof(uint32_t));

    for (int i = 0; i < 6; ++i) {
        uint32_t ins = insns[i];
        if (isByte && (ins & 0xffc00000U) == 0x39400000U && ((ins >> 5) & 0x1f) == 0 && (ins & 0x1f) == 0) {
            uint32_t off = (ins >> 10) & 0xfffU;
            if (off >= 0x10 && off < 0x4000) return off;
        }
        if (!isByte && expectPointer && (ins & 0xffc00000U) == 0xf9400000U && ((ins >> 5) & 0x1f) == 0 && (ins & 0x1f) == 0) {
            uint32_t off = ((ins >> 10) & 0xfffU) * 8U;
            if (off >= 0x10 && off < 0x4000) return off;
        }
        if (!isByte && !expectPointer && (ins & 0xffc00000U) == 0xb9400000U && ((ins >> 5) & 0x1f) == 0 && (ins & 0x1f) == 0) {
            uint32_t off = ((ins >> 10) & 0xfffU) * 4U;
            if (off >= 0x10 && off < 0x4000) return off;
        }
        if (ins == 0xd65f03c0U) break;
    }
    uint32_t thisMask = (1U << 0);
    int maxBranchIdx = 0;
    for (int i = 0; i < 160; ++i) {
        uint32_t ins = insns[i];
        if (ins == 0 && i > maxBranchIdx) break;
        if (ins == 0xd65f03c0U) {
            if (i >= maxBranchIdx) break;
            continue;
        }
        if (i >= 4 && i > maxBranchIdx &&
            ((ins & 0xff8003ffU) == 0xd10003ffU || (ins & 0xffc07fffU) == 0xa9807bfdU)) {
            break;
        }
        if ((ins & 0xfc000000U) == 0x14000000U) {
            int32_t imm26 = (int32_t)(ins & 0x03ffffffU);
            if (imm26 & 0x02000000) imm26 -= 0x04000000;
            int tgt = i + imm26;
            if (imm26 > 0 && tgt < 160 && tgt > maxBranchIdx) maxBranchIdx = tgt;
            continue;
        }
        if ((ins & 0xff000010U) == 0x54000000U || (ins & 0x7e000000U) == 0x34000000U) {
            int32_t imm19 = (int32_t)((ins >> 5) & 0x7ffffU);
            if (imm19 & 0x40000) imm19 -= 0x80000;
            int tgt = i + imm19;
            if (imm19 > 0 && tgt < 160 && tgt > maxBranchIdx) maxBranchIdx = tgt;
            continue;
        }
        if ((ins & 0x7e000000U) == 0x36000000U) {
            int32_t imm14 = (int32_t)((ins >> 5) & 0x3fffU);
            if (imm14 & 0x2000) imm14 -= 0x4000;
            int tgt = i + imm14;
            if (imm14 > 0 && tgt < 160 && tgt > maxBranchIdx) maxBranchIdx = tgt;
            continue;
        }
        if ((ins & 0xffe0ffe0U) == 0xaa0003e0U) {
            uint32_t rd = ins & 0x1fU;
            uint32_t rm = (ins >> 16) & 0x1fU;
            if (rd < 31) {
                if (rm < 31 && (thisMask & (1U << rm))) thisMask |= (1U << rd);
                else thisMask &= ~(1U << rd);
            }
            continue;
        }
        if ((ins & 0xfc000000U) == 0x94000000U) {
            thisMask &= ~0x0007ffffU;
            continue;
        }
        if ((ins & 0x1f000000U) == 0x10000000U || (ins & 0x1f800000U) == 0x12800000U) {
            uint32_t rd = ins & 0x1fU;
            if (rd < 31) thisMask &= ~(1U << rd);
            continue;
        }
        uint32_t rn = (ins >> 5) & 0x1fU;
        if (rn < 31 && (thisMask & (1U << rn))) {
            if (isByte) {
                if ((ins & 0xffc00000U) == 0x39400000U) {
                    uint32_t off = (ins >> 10) & 0xfffU;
                    if (off >= 0x10 && off < 0x4000) return off;
                }
            } else if (expectPointer) {
                if ((ins & 0xffc00000U) == 0xf9400000U) {
                    uint32_t off = ((ins >> 10) & 0xfffU) * 8U;
                    if (off >= 0x10 && off < 0x4000) return off;
                }
            } else {
                if ((ins & 0xffc00000U) == 0xb9400000U) {
                    uint32_t off = ((ins >> 10) & 0xfffU) * 4U;
                    if (off >= 0x10 && off < 0x4000) return off;
                }
            }
        }
        if ((ins & 0xffc00000U) == 0xf9400000U || (ins & 0xffc00000U) == 0xb9400000U ||
            (ins & 0xffc00000U) == 0xb9800000U || (ins & 0xffc00000U) == 0x39400000U ||
            (ins & 0xffc00000U) == 0x79400000U) {
            uint32_t rt = ins & 0x1fU;
            if (rt < 31) thisMask &= ~(1U << rt);
        } else if ((ins & 0x7e400000U) == 0x28400000U) {
            uint32_t rt = ins & 0x1fU, rt2 = (ins >> 10) & 0x1fU;
            if (rt < 31) thisMask &= ~(1U << rt);
            if (rt2 < 31) thisMask &= ~(1U << rt2);
        }
    }
    return 0;
}

static uint64_t FFFindICallNativeFn(const FFMachORanges *mr, const char *icallName) {
    uint64_t strAddr = FFFindCStringInRange(mr->cstringStart, mr->cstringEnd, icallName);
    if (!strAddr) return 0;
    uint64_t tpage = strAddr & ~0xfffULL;
    // Unity engine C++ code sits inside __text (typically first 24MB of __text)
    uint64_t scanEnd = MIN(mr->textEnd, mr->textStart + 0x1800000ULL);
    const size_t pageSz = 0x4000;
    uint32_t *buf = malloc(pageSz + 32);
    if (!buf) return 0;
    uint64_t nativeFn = 0;
    uint64_t prevPageEnd = 0;
    size_t overlapInsns = 0;

    uint64_t page = mr->textStart & ~((uint64_t)pageSz - 1ULL);
    for (; page < scanEnd; page += pageSz) {
        uint64_t sliceStart = MAX(mr->textStart, page);
        uint64_t sliceEnd = MIN(scanEnd, page + pageSz);
        size_t toRead = (size_t)(sliceEnd - sliceStart);
        if (toRead < 16) {
            overlapInsns = 0;
            prevPageEnd = 0;
            continue;
        }
        if (prevPageEnd != sliceStart) overlapInsns = 0;
        if (!FFProcMemReadRetry(sliceStart, buf + overlapInsns, toRead)) {
            overlapInsns = 0;
            prevPageEnd = 0;
            continue;
        }
        size_t count = overlapInsns + (toRead / 4);
        uint64_t basePC = sliceStart - overlapInsns * 4ULL;
        for (size_t i = 0; i + 4 <= count; ++i) {
            uint32_t i1 = buf[i];
            if ((i1 & 0x9f000000U) != 0x90000000U) continue;
            uint64_t pc = basePC + i * 4ULL;
            uint64_t immlo = (i1 >> 29) & 3ULL, immhi = (i1 >> 5) & 0x7ffffULL;
            int64_t imm = (int64_t)(((immhi << 2) | immlo) << 12);
            if (imm & (1LL << 32)) imm -= (1LL << 33);
            if ((pc & ~0xfffULL) + (uint64_t)imm != tpage) continue;
            uint64_t addr = 0;
            uint32_t reg = 0;
            if (FFDecodeADRPAdd(pc, i1, buf[i + 1], &addr, &reg) && addr == strAddr) {
                uint64_t fn = 0;
                uint32_t reg2 = 0;
                if (FFDecodeADRPAdd(pc + 8, buf[i + 2], buf[i + 3], &fn, &reg2) && reg2 == 1) {
                    nativeFn = fn;
                    break;
                }
            }
        }
        if (nativeFn) break;
        overlapInsns = count >= 8 ? 8 : count;
        if (overlapInsns > 0) {
            memmove(buf, buf + count - overlapInsns, overlapInsns * 4);
        }
        prevPageEnd = sliceEnd;
    }
    free(buf);
    return nativeFn;
}

#pragma mark - IL2CPP Metadata Parser (In-Memory)

typedef struct {
    char name[64];
    uint32_t methodCount;
    uint64_t methodPtrs;
} FFIL2CPPCgmEntry;

typedef struct {
    uint64_t metaBase;
    uint32_t strOff;
    uint32_t strSz;
    uint32_t tdOff;
    uint32_t tdCount;
    uint32_t tdStride;
    uint32_t fOff;
    uint32_t fCount;
    uint32_t mOff;
    uint32_t mCount;
    uint32_t mStride;
    uint32_t imgOff;
    uint32_t imgCount;
    uint32_t typesCount;
    uint64_t fieldOffsetsTable; // in UnityFramework
    uint64_t typesTable;        // in UnityFramework
    uint64_t assemblyCSharpMethodPtrs;
    uint32_t assemblyCSharpMethodCount;
    uint64_t acCodeGenModuleVA;
    FFIL2CPPCgmEntry cgModules[256];
    uint32_t cgModuleCount;

    // Lazy 16KB VA-aligned metadata page caches (freed when FFResolveDynamicOffsets exits; 0=unqueried, 1=loaded, no negative poisoning)
    uint64_t strStartVA;
    uint64_t strPageBase;
    size_t strHeadPad;
    uint32_t strPageCount;
    uint8_t *strCache;
    uint8_t *strPageState;
    uint64_t tdStartVA;
    uint64_t tdPageBase;
    size_t tdHeadPad;
    uint32_t tdPageCount;
    uint8_t *tdCache;
    uint8_t *tdPageState;
    uint64_t fStartVA;
    uint64_t fPageBase;
    size_t fHeadPad;
    uint32_t fPageCount;
    uint8_t *fCache;
    uint8_t *fPageState;
    uint64_t mStartVA;
    uint64_t mPageBase;
    size_t mHeadPad;
    uint32_t mPageCount;
    uint8_t *mCache;
    uint8_t *mPageState;
} FFIL2CPPContext;

static void FFFreeIL2CPPContext(FFIL2CPPContext *ctx) {
    if (!ctx) return;
    free(ctx->strCache);     ctx->strCache = NULL;
    free(ctx->strPageState); ctx->strPageState = NULL;
    free(ctx->tdCache);      ctx->tdCache = NULL;
    free(ctx->tdPageState);  ctx->tdPageState = NULL;
    free(ctx->fCache);       ctx->fCache = NULL;
    free(ctx->fPageState);   ctx->fPageState = NULL;
    free(ctx->mCache);       ctx->mCache = NULL;
    free(ctx->mPageState);   ctx->mPageState = NULL;
    ctx->strPageCount = 0;
    ctx->tdPageCount = 0;
    ctx->fPageCount = 0;
    ctx->mPageCount = 0;
}

static BOOL FFEnsureStrPage(FFIL2CPPContext *ctx, uint32_t pageIdx) {
    if (!ctx || !ctx->strCache || !ctx->strPageState || pageIdx >= ctx->strPageCount) return NO;
    if (ctx->strPageState[pageIdx] == 1) return YES;
    uint64_t pageVA = ctx->strPageBase + (uint64_t)pageIdx * 0x4000ULL;
    uint64_t strEndVA = ctx->strStartVA + (uint64_t)ctx->strSz;
    uint64_t rStart = MAX(pageVA, ctx->strStartVA);
    uint64_t rEnd = MIN(pageVA + 0x4000ULL, strEndVA);
    if (rEnd <= rStart) return NO;
    size_t toRead = (size_t)(rEnd - rStart);
    if (FFProcMemReadRetry(rStart, ctx->strCache + (size_t)(rStart - ctx->strPageBase), toRead)) {
        ctx->strPageState[pageIdx] = 1;
        return YES;
    }
    FFProcMemFlushTLB();
    if (FFProcMemReadRetry(rStart, ctx->strCache + (size_t)(rStart - ctx->strPageBase), toRead)) {
        ctx->strPageState[pageIdx] = 1;
        return YES;
    }
    return NO;
}

static BOOL FFEnsureTdPage(FFIL2CPPContext *ctx, uint32_t pageIdx) {
    if (!ctx || !ctx->tdCache || !ctx->tdPageState || pageIdx >= ctx->tdPageCount) return NO;
    if (ctx->tdPageState[pageIdx] == 1) return YES;
    uint64_t pageVA = ctx->tdPageBase + (uint64_t)pageIdx * 0x4000ULL;
    uint64_t tdEndVA = ctx->tdStartVA + (uint64_t)ctx->tdCount * (uint64_t)ctx->tdStride;
    uint64_t rStart = MAX(pageVA, ctx->tdStartVA);
    uint64_t rEnd = MIN(pageVA + 0x4000ULL, tdEndVA);
    if (rEnd <= rStart) return NO;
    size_t toRead = (size_t)(rEnd - rStart);
    if (FFProcMemReadRetry(rStart, ctx->tdCache + (size_t)(rStart - ctx->tdPageBase), toRead)) {
        ctx->tdPageState[pageIdx] = 1;
        return YES;
    }
    FFProcMemFlushTLB();
    if (FFProcMemReadRetry(rStart, ctx->tdCache + (size_t)(rStart - ctx->tdPageBase), toRead)) {
        ctx->tdPageState[pageIdx] = 1;
        return YES;
    }
    return NO;
}

static BOOL FFEnsureFieldPage(FFIL2CPPContext *ctx, uint32_t pageIdx) {
    if (!ctx || !ctx->fCache || !ctx->fPageState || pageIdx >= ctx->fPageCount) return NO;
    if (ctx->fPageState[pageIdx] == 1) return YES;
    uint64_t pageVA = ctx->fPageBase + (uint64_t)pageIdx * 0x4000ULL;
    uint64_t fEndVA = ctx->fStartVA + (uint64_t)ctx->fCount * 12ULL;
    uint64_t rStart = MAX(pageVA, ctx->fStartVA);
    uint64_t rEnd = MIN(pageVA + 0x4000ULL, fEndVA);
    if (rEnd <= rStart) return NO;
    size_t toRead = (size_t)(rEnd - rStart);
    if (FFProcMemReadRetry(rStart, ctx->fCache + (size_t)(rStart - ctx->fPageBase), toRead)) {
        ctx->fPageState[pageIdx] = 1;
        return YES;
    }
    FFProcMemFlushTLB();
    if (FFProcMemReadRetry(rStart, ctx->fCache + (size_t)(rStart - ctx->fPageBase), toRead)) {
        ctx->fPageState[pageIdx] = 1;
        return YES;
    }
    return NO;
}

static BOOL FFEnsureMethodPage(FFIL2CPPContext *ctx, uint32_t pageIdx) {
    if (!ctx || !ctx->mCache || !ctx->mPageState || pageIdx >= ctx->mPageCount) return NO;
    if (ctx->mPageState[pageIdx] == 1) return YES;
    uint64_t pageVA = ctx->mPageBase + (uint64_t)pageIdx * 0x4000ULL;
    uint64_t mEndVA = ctx->mStartVA + (uint64_t)ctx->mCount * (uint64_t)ctx->mStride;
    uint64_t rStart = MAX(pageVA, ctx->mStartVA);
    uint64_t rEnd = MIN(pageVA + 0x4000ULL, mEndVA);
    if (rEnd <= rStart) return NO;
    size_t toRead = (size_t)(rEnd - rStart);
    if (FFProcMemReadRetry(rStart, ctx->mCache + (size_t)(rStart - ctx->mPageBase), toRead)) {
        ctx->mPageState[pageIdx] = 1;
        return YES;
    }
    FFProcMemFlushTLB();
    if (FFProcMemReadRetry(rStart, ctx->mCache + (size_t)(rStart - ctx->mPageBase), toRead)) {
        ctx->mPageState[pageIdx] = 1;
        return YES;
    }
    return NO;
}

static BOOL FFReadTypeDef(const FFIL2CPPContext *cctx, uint32_t tid, uint32_t outU[24]) {
    if (!cctx || tid >= cctx->tdCount || !outU) return NO;
    FFIL2CPPContext *ctx = (FFIL2CPPContext *)cctx;
    if (ctx->tdCache && ctx->tdPageState && ctx->tdStartVA != 0) {
        uint64_t va = ctx->tdStartVA + (uint64_t)tid * (uint64_t)ctx->tdStride;
        uint32_t p0 = (uint32_t)((va - ctx->tdPageBase) >> 14);
        uint32_t p1 = (uint32_t)(((va + ctx->tdStride - 1ULL) - ctx->tdPageBase) >> 14);
        if (!FFEnsureTdPage(ctx, p0) || (p1 != p0 && !FFEnsureTdPage(ctx, p1))) {
            return NO;
        }
        memcpy(outU, ctx->tdCache + ctx->tdHeadPad + (size_t)tid * (size_t)ctx->tdStride, ctx->tdStride);
        return YES;
    }
    return FFProcMemReadRetry(ctx->metaBase + ctx->tdOff + (uint64_t)tid * (uint64_t)ctx->tdStride, outU, ctx->tdStride);
}

static BOOL FFReadFieldDef(const FFIL2CPPContext *cctx, uint32_t fieldIdx, uint32_t outF[3]) {
    if (!cctx || fieldIdx >= cctx->fCount || !outF) return NO;
    FFIL2CPPContext *ctx = (FFIL2CPPContext *)cctx;
    if (ctx->fCache && ctx->fPageState && ctx->fStartVA != 0) {
        uint64_t va = ctx->fStartVA + (uint64_t)fieldIdx * 12ULL;
        uint32_t p0 = (uint32_t)((va - ctx->fPageBase) >> 14);
        uint32_t p1 = (uint32_t)(((va + 11ULL) - ctx->fPageBase) >> 14);
        if (!FFEnsureFieldPage(ctx, p0) || (p1 != p0 && !FFEnsureFieldPage(ctx, p1))) {
            return NO;
        }
        memcpy(outF, ctx->fCache + ctx->fHeadPad + (size_t)fieldIdx * 12U, 12U);
        return YES;
    }
    return FFProcMemReadRetry(ctx->metaBase + ctx->fOff + (uint64_t)fieldIdx * 12ULL, outF, 12U);
}

static BOOL FFReadMethodDef(const FFIL2CPPContext *cctx, uint32_t methodIdx, uint32_t outM[10]) {
    if (!cctx || methodIdx >= cctx->mCount || !outM) return NO;
    FFIL2CPPContext *ctx = (FFIL2CPPContext *)cctx;
    if (ctx->mCache && ctx->mPageState && ctx->mStartVA != 0) {
        uint64_t va = ctx->mStartVA + (uint64_t)methodIdx * (uint64_t)ctx->mStride;
        uint32_t p0 = (uint32_t)((va - ctx->mPageBase) >> 14);
        uint32_t p1 = (uint32_t)(((va + ctx->mStride - 1ULL) - ctx->mPageBase) >> 14);
        if (!FFEnsureMethodPage(ctx, p0) || (p1 != p0 && !FFEnsureMethodPage(ctx, p1))) {
            return NO;
        }
        memcpy(outM, ctx->mCache + ctx->mHeadPad + (size_t)methodIdx * (size_t)ctx->mStride, ctx->mStride);
        return YES;
    }
    return FFProcMemReadRetry(ctx->metaBase + ctx->mOff + (uint64_t)methodIdx * (uint64_t)ctx->mStride, outM, ctx->mStride);
}

static const char *FFMetaCStr(const FFIL2CPPContext *cctx, uint32_t idx, char *buf, size_t bufSz) {
    if (!cctx || !buf || bufSz < 2 || idx >= cctx->strSz) {
        if (buf && bufSz > 0) buf[0] = '\0';
        return "";
    }
    FFIL2CPPContext *ctx = (FFIL2CPPContext *)cctx;
    if (ctx->strCache && ctx->strPageState && ctx->strStartVA != 0) {
        uint64_t va = ctx->strStartVA + (uint64_t)idx;
        uint32_t p0 = (uint32_t)((va - ctx->strPageBase) >> 14);
        if (FFEnsureStrPage(ctx, p0)) {
            size_t cacheOff = ctx->strHeadPad + (size_t)idx;
            size_t pageRem = (size_t)(0x4000ULL - ((va - ctx->strPageBase) & 0x3fffULL));
            size_t totalRem = (size_t)(ctx->strSz - idx);
            size_t safePageAvail = MIN(pageRem, totalRem);
            const char *raw = (const char *)(ctx->strCache + cacheOff);
            if (memchr(raw, '\0', safePageAvail) != NULL) {
                return raw;
            }
            if (totalRem > safePageAvail && FFEnsureStrPage(ctx, p0 + 1U)) {
                size_t twoPageRem = MIN(totalRem, pageRem + 0x4000U);
                size_t copyLen = MIN(bufSz - 1, twoPageRem);
                memcpy(buf, raw, copyLen);
                buf[copyLen] = '\0';
                return buf;
            }
        }
    }

    size_t len = MIN(bufSz - 1, (size_t)(ctx->strSz - idx));
    uint64_t va = ctx->metaBase + ctx->strOff + idx;
    size_t toPageEnd = (size_t)(0x4000ULL - (va & 0x3fffULL));
    if (len > toPageEnd && toPageEnd > 0) {
        if (!FFProcMemReadRetry(va, buf, len)) {
            if (!FFProcMemReadRetry(va, buf, toPageEnd)) {
                buf[0] = '\0';
                return "";
            }
            size_t tail = len - toPageEnd;
            if (!FFProcMemReadRetry(va + toPageEnd, buf + toPageEnd, tail)) {
                len = toPageEnd;
            }
        }
    } else if (!FFProcMemReadRetry(va, buf, len)) {
        buf[0] = '\0';
        return "";
    }
    buf[len] = '\0';
    return buf;
}

static NSString *FFMetaStr(const FFIL2CPPContext *ctx, uint32_t idx) {
    char buf[160] = {0};
    const char *s = FFMetaCStr(ctx, idx, buf, sizeof(buf));
    return [NSString stringWithUTF8String:s] ?: @"";
}

static BOOL FFVerifyInitializedTypeInfoName(uint64_t ufBase,
                                            uint64_t rva,
                                            uint32_t nameOffset,
                                            const char *expectedSubstr) {
    if (!ufBase || !rva || rva >= 0x20000000ULL) return NO;
    uint64_t cls = 0;
    if (!FFProcReadU64Retry(ufBase + rva, &cls)) return NO;
    cls &= 0x0000ffffffffffffULL;
    if (cls < 0x100000000ULL || cls >= 0x0000800000000000ULL || (cls & 7ULL) != 0) {
        return NO;
    }
    uint64_t namePtr = 0;
    if (!FFProcReadU64Retry(cls + nameOffset, &namePtr)) return NO;
    namePtr &= 0x0000ffffffffffffULL;
    if (namePtr < 0x100000000ULL || namePtr >= 0x0000800000000000ULL) {
        return NO;
    }
    char nm[64] = {0};
    if (!FFProcReadCString(namePtr, nm, sizeof(nm)) || nm[0] == '\0') return NO;
    return expectedSubstr ? (strstr(nm, expectedSubstr) != NULL) : YES;
}

static BOOL FFVerifyLiveTypeInfoExact(uint64_t ufBase,
                                      uint64_t rva,
                                      uint32_t nameOffset,
                                      const char *expectedNs,
                                      const char *expectedName) {
    if (!ufBase || !rva || rva >= 0x20000000ULL || !expectedName) return NO;
    uint64_t cls = 0;
    if (!FFProcReadU64Retry(ufBase + rva, &cls) ||
        cls < 0x100000000ULL || cls >= 0x0000800000000000ULL || (cls & 7ULL) != 0) {
        return NO;
    }
    uint64_t namePtr = 0;
    if (!FFProcReadU64Retry(cls + nameOffset, &namePtr) ||
        namePtr < 0x100000000ULL || namePtr >= 0x0000800000000000ULL) {
        return NO;
    }
    char nm[64] = {0};
    if (!FFProcReadCString(namePtr, nm, sizeof(nm)) || nm[0] == '\0') return NO;
    if (strcmp(nm, expectedName) != 0) return NO;
    if (expectedNs && expectedNs[0] != '\0') {
        uint64_t nsPtr = 0;
        if (!FFProcReadU64Retry(cls + nameOffset + 8U, &nsPtr) ||
            nsPtr < 0x100000000ULL || nsPtr >= 0x0000800000000000ULL) {
            return NO;
        }
        char ns[64] = {0};
        if (!FFProcReadCString(nsPtr, ns, sizeof(ns))) return NO;
        if (strcmp(ns, expectedNs) != 0) return NO;
    }
    return YES;
}

static BOOL FFValidateCodeGenModule(uint64_t cgm,
                                    const FFMachORanges *mr,
                                    uint64_t upperBound,
                                    uint32_t *outCnt,
                                    uint64_t *outPtrs) {
    if (!cgm || !mr) return NO;
    struct __attribute__((packed)) {
        uint64_t namePtr;
        uint32_t methodCount;
        uint32_t pad0;
        uint64_t methodPtrs;
    } rec = {0};
    if (!FFProcMemReadRetry(cgm, &rec, sizeof(rec))) return NO;
    // Assembly-CSharp in Free Fire has 308,384+ methods; allow up to 1,000,000 while rejecting corrupt 485M counts
    if (rec.pad0 != 0U || rec.methodCount == 0U || rec.methodCount > 1000000U) return NO;
    uint64_t mptrs = rec.methodPtrs & 0x0000ffffffffffffULL;
    if (mptrs < mr->ufBase || mptrs >= upperBound) return NO;
    if ((upperBound - mptrs) < (uint64_t)rec.methodCount * 8ULL) return NO;

    // Optional sanity check on leading entries when resident: reject only if a non-zero slot points outside __text
    uint32_t sampleN = (rec.methodCount < 8U) ? rec.methodCount : 8U;
    uint64_t sample[8] = {0};
    if (FFProcMemRead(mptrs, sample, (size_t)sampleN * sizeof(uint64_t))) {
        for (uint32_t i = 0; i < sampleN; ++i) {
            uint64_t fn = sample[i] & 0x0000ffffffffffffULL;
            if (fn == 0ULL) continue;
            if (fn < 0x10000000ULL) fn += mr->ufBase;
            if (fn < mr->textStart || fn >= mr->textEnd) return NO;
        }
    }
    if (outCnt) *outCnt = rec.methodCount;
    if (outPtrs) *outPtrs = mptrs;
    return YES;
}

static BOOL FFInitIL2CPPContext(const FFTargetProcessInfo *pi,
                                const FFMachORanges *mr,
                                FFIL2CPPContext *ctx,
                                void (^logger)(NSString *)) {
    memset(ctx, 0, sizeof(*ctx));
    if (!pi->globalMetadataAddr) return NO;
    uint32_t hdr[66] = {0};
    if (!FFProcMemReadRetry(pi->globalMetadataAddr, hdr, sizeof(hdr))) return NO;
    if (hdr[0] != 0xFAB11BAFU) return NO;

    ctx->metaBase = pi->globalMetadataAddr;
    ctx->strOff = hdr[6];
    ctx->strSz = hdr[7];
    ctx->mOff = hdr[12];
    uint32_t mSz = hdr[13];
    ctx->mStride = (mSz % 40 == 0) ? 40 : ((mSz % 36 == 0) ? 36 : 40);
    ctx->mCount = mSz / ctx->mStride;
    ctx->fOff = hdr[24];
    ctx->fCount = hdr[25] / 12;

    // Detect TypeDefinition offset & stride (v29/v31: pair 20 at byte 0xa0, stride 88)
    uint32_t tdOff = hdr[40], tdSz = hdr[41];
    if (tdSz % 88 == 0 && tdSz > 0) {
        ctx->tdOff = tdOff;
        ctx->tdStride = 88;
        ctx->tdCount = tdSz / 88;
    } else if (tdSz % 92 == 0 && tdSz > 0) {
        ctx->tdOff = tdOff;
        ctx->tdStride = 92;
        ctx->tdCount = tdSz / 92;
    } else {
        return NO;
    }

    // Locate images table (pair 21 at byte 0xa8, 40B each)
    ctx->imgOff = hdr[42];
    ctx->imgCount = hdr[43] / 40;

    // Locate Assembly-CSharp.dll CodeGenModule in UnityFramework (scanning past non-CGM refs)
    uint64_t upperDataBound = MAX(mr->dataEnd, mr->dataConstEnd);
    uint64_t lowerDataBound = (mr->dataStart && mr->dataConstStart)
        ? MIN(mr->dataStart, mr->dataConstStart)
        : (mr->dataStart ? mr->dataStart : mr->dataConstStart);
    uint64_t acStr = FFFindCStringInRange(mr->cstringStart, mr->cstringEnd, "Assembly-CSharp.dll");
    if (!acStr) {
        FFProcMemFlushTLB();
        acStr = FFFindCStringInRange(mr->cstringStart, mr->cstringEnd, "Assembly-CSharp.dll");
    }
    while (acStr && !ctx->acCodeGenModuleVA) {
        uint64_t ranges[2][2] = {{mr->dataConstStart, mr->dataConstEnd}, {mr->dataStart, mr->dataEnd}};
        for (int ri = 0; ri < 2 && !ctx->acCodeGenModuleVA; ++ri) {
            uint64_t scanCur = ranges[ri][0], scanEnd = ranges[ri][1];
            while (scanCur && scanCur + 8 <= scanEnd) {
                uint64_t hit = FFFindU64InRange(scanCur, scanEnd, acStr, 8);
                if (!hit) break;
                uint32_t mcnt = 0;
                uint64_t mptrs = 0;
                if (FFValidateCodeGenModule(hit, mr, upperDataBound, &mcnt, &mptrs) && mcnt > 1000U) {
                    ctx->assemblyCSharpMethodCount = mcnt;
                    ctx->assemblyCSharpMethodPtrs = mptrs;
                    ctx->acCodeGenModuleVA = hit;
                    break;
                }
                scanCur = hit + 8;
            }
        }
        if (!ctx->acCodeGenModuleVA && acStr + 20 < mr->cstringEnd) {
            acStr = FFFindCStringInRange(acStr + 1, mr->cstringEnd, "Assembly-CSharp.dll");
        } else {
            break;
        }
    }

    // Locate MetadataRegistration -> fieldOffsets & types table AND g_CodeGenModules[] in __DATA_CONST
    uint64_t acArrSlotVA = 0;
    uint8_t *pageBuf = malloc(16384);
    if (pageBuf) {
        for (uint64_t cur = mr->dataConstStart; cur + 8 <= mr->dataConstEnd; ) {
            uint64_t nextPage = (cur & ~0x3fffULL) + 0x4000ULL;
            size_t toRead = (size_t)MIN(nextPage - cur, mr->dataConstEnd - cur);
            if (toRead >= 8 && FFProcMemReadRetry(cur, pageBuf, toRead)) {
                for (size_t i = 0; i + 8 <= toRead; i += 8) {
                    uint64_t v = 0;
                    memcpy(&v, pageBuf + i, 8);
                    if (ctx->acCodeGenModuleVA && !acArrSlotVA && v == ctx->acCodeGenModuleVA) {
                        uint64_t slot = cur + i;
                        if (slot >= mr->dataConstStart + 8 && slot + 16 <= mr->dataConstEnd) {
                            // Confirm this slot sits inside g_CodeGenModules[] (adjacent entry is also a valid .dll CodeGenModule)
                            uint64_t adj[2] = {0, 0};
                            BOOL hasAdj = NO;
                            FFProcReadU64Retry(slot - 8, &adj[0]);
                            FFProcReadU64Retry(slot + 8, &adj[1]);
                            for (int ai = 0; ai < 2; ++ai) {
                                uint64_t am = adj[ai];
                                uint64_t anp = 0;
                                uint32_t amc = 0;
                                uint64_t amp = 0;
                                if (am >= lowerDataBound && am < upperDataBound &&
                                    FFProcReadU64Retry(am, &anp) &&
                                    anp >= mr->cstringStart && anp < mr->cstringEnd &&
                                    FFValidateCodeGenModule(am, mr, upperDataBound, &amc, &amp)) {
                                    hasAdj = YES;
                                    break;
                                }
                            }
                            if (hasAdj) acArrSlotVA = slot;
                        }
                    }
                    if ((!ctx->fieldOffsetsTable || !ctx->typesTable) && v == (uint64_t)ctx->tdCount) {
                        uint64_t pos = cur + i;
                        if (pos >= mr->dataConstStart + 0x20 && pos + 16 <= mr->dataConstEnd) {
                            uint32_t typesCnt = 0;
                            uint64_t foPtr = 0, typesPtr = 0;
                            if (FFProcReadU32Retry(pos - 0x20, &typesCnt) &&
                                typesCnt >= ctx->tdCount && typesCnt < 500000U &&
                                FFProcReadU64Retry(pos + 8, &foPtr) &&
                                FFProcReadU64Retry(pos - 0x18, &typesPtr) &&
                                foPtr >= mr->ufBase && foPtr < upperDataBound &&
                                typesPtr >= mr->ufBase && typesPtr < upperDataBound) {
                                ctx->typesCount = typesCnt;
                                ctx->fieldOffsetsTable = foPtr;
                                ctx->typesTable = typesPtr;
                            }
                        }
                    }
                }
            }
            cur += (toRead > 0) ? toRead : 0x4000ULL;
            if (ctx->fieldOffsetsTable && ctx->typesTable && (!ctx->acCodeGenModuleVA || acArrSlotVA)) break;
        }
        free(pageBuf);
    }

    // Enumerate g_CodeGenModules[] around acArrSlotVA so UnityEngine.CoreModule/UI/GCommon are never missed
    if (acArrSlotVA) {
        uint64_t tblStart = acArrSlotVA;
        for (int back = 0; back < 256 && tblStart >= mr->dataConstStart + 8; ++back) {
            uint64_t prevMod = 0, prevNmPtr = 0;
            if (!FFProcReadU64Retry(tblStart - 8, &prevMod) ||
                prevMod < lowerDataBound || prevMod >= upperDataBound) break;
            if (!FFProcReadU64Retry(prevMod, &prevNmPtr) ||
                prevNmPtr < mr->cstringStart || prevNmPtr >= mr->cstringEnd) break;
            char nm[96] = {0};
            if (!FFProcReadCString(prevNmPtr, nm, sizeof(nm)) || nm[0] == '\0') break;
            if (!strstr(nm, ".dll") && strcmp(nm, "__main__") != 0) break;
            tblStart -= 8;
        }
        uint32_t maxSlots = (ctx->imgCount > 0 && ctx->imgCount <= 256) ? ctx->imgCount : 256U;
        for (uint32_t si = 0; si < maxSlots && tblStart + (uint64_t)si * 8ULL + 8 <= mr->dataConstEnd && ctx->cgModuleCount < 256U; ++si) {
            uint64_t mod = 0, nmPtr = 0, mptrs = 0;
            uint32_t mcnt = 0;
            if (!FFProcReadU64Retry(tblStart + (uint64_t)si * 8ULL, &mod) ||
                mod < lowerDataBound || mod >= upperDataBound) break;
            if (!FFProcReadU64Retry(mod, &nmPtr) ||
                nmPtr < mr->cstringStart || nmPtr >= mr->cstringEnd) continue;
            char nm[64] = {0};
            if (!FFProcReadCString(nmPtr, nm, sizeof(nm)) || nm[0] == '\0') continue;
            if (FFValidateCodeGenModule(mod, mr, upperDataBound, &mcnt, &mptrs)) {
                FFIL2CPPCgmEntry *ce = &ctx->cgModules[ctx->cgModuleCount++];
                strlcpy(ce->name, nm, sizeof(ce->name));
                ce->methodCount = mcnt;
                ce->methodPtrs = mptrs;
            }
        }
    }

    FFLog(logger, @"IL2CPP: td=%u f=%u m=%u acPtrs=%#llx fieldOffsets=%#llx types=%#llx",
          ctx->tdCount, ctx->fCount, ctx->mCount,
          ctx->assemblyCSharpMethodPtrs, ctx->fieldOffsetsTable, ctx->typesTable);
    if (ctx->assemblyCSharpMethodPtrs == 0 || ctx->fieldOffsetsTable == 0 || ctx->typesTable == 0) {
        return NO;
    }

    if (ctx->strSz > 0 && ctx->strSz <= 64U * 1024U * 1024U) {
        uint64_t strStart = ctx->metaBase + ctx->strOff;
        uint64_t strEnd = strStart + (uint64_t)ctx->strSz;
        uint64_t strBase = strStart & ~0x3fffULL;
        uint32_t sPages = (uint32_t)(((strEnd - strBase) + 0x3fffULL) >> 14);
        if (sPages > 0 && sPages <= 4096U) {
            ctx->strStartVA = strStart;
            ctx->strPageBase = strBase;
            ctx->strHeadPad = (size_t)(strStart - strBase);
            ctx->strPageCount = sPages;
            ctx->strCache = calloc((size_t)sPages, 0x4000U);
            ctx->strPageState = calloc((size_t)sPages, 1U);
            if (!ctx->strCache || !ctx->strPageState) {
                free(ctx->strCache); ctx->strCache = NULL;
                free(ctx->strPageState); ctx->strPageState = NULL;
                ctx->strPageCount = 0;
            }
        }
    }
    uint64_t tdBytes = (uint64_t)ctx->tdCount * (uint64_t)ctx->tdStride;
    if (tdBytes > 0 && tdBytes <= 64ULL * 1024ULL * 1024ULL) {
        uint64_t tdStart = ctx->metaBase + ctx->tdOff;
        uint64_t tdEnd = tdStart + tdBytes;
        uint64_t tdBase = tdStart & ~0x3fffULL;
        uint32_t tPages = (uint32_t)(((tdEnd - tdBase) + 0x3fffULL) >> 14);
        if (tPages > 0 && tPages <= 4096U) {
            ctx->tdStartVA = tdStart;
            ctx->tdPageBase = tdBase;
            ctx->tdHeadPad = (size_t)(tdStart - tdBase);
            ctx->tdPageCount = tPages;
            ctx->tdCache = calloc((size_t)tPages, 0x4000U);
            ctx->tdPageState = calloc((size_t)tPages, 1U);
            if (!ctx->tdCache || !ctx->tdPageState) {
                free(ctx->tdCache); ctx->tdCache = NULL;
                free(ctx->tdPageState); ctx->tdPageState = NULL;
                ctx->tdPageCount = 0;
            }
        }
    }
    uint64_t fBytes = (uint64_t)ctx->fCount * 12ULL;
    if (fBytes > 0 && fBytes <= 64ULL * 1024ULL * 1024ULL) {
        uint64_t fStart = ctx->metaBase + ctx->fOff;
        uint64_t fEnd = fStart + fBytes;
        uint64_t fBase = fStart & ~0x3fffULL;
        uint32_t fPages = (uint32_t)(((fEnd - fBase) + 0x3fffULL) >> 14);
        if (fPages > 0 && fPages <= 4096U) {
            ctx->fStartVA = fStart;
            ctx->fPageBase = fBase;
            ctx->fHeadPad = (size_t)(fStart - fBase);
            ctx->fPageCount = fPages;
            ctx->fCache = calloc((size_t)fPages, 0x4000U);
            ctx->fPageState = calloc((size_t)fPages, 1U);
            if (!ctx->fCache || !ctx->fPageState) {
                free(ctx->fCache); ctx->fCache = NULL;
                free(ctx->fPageState); ctx->fPageState = NULL;
                ctx->fPageCount = 0;
            }
        }
    }
    uint64_t mBytes = (uint64_t)ctx->mCount * (uint64_t)ctx->mStride;
    if (mBytes > 0 && mBytes <= 64ULL * 1024ULL * 1024ULL) {
        uint64_t mStart = ctx->metaBase + ctx->mOff;
        uint64_t mEnd = mStart + mBytes;
        uint64_t mBase = mStart & ~0x3fffULL;
        uint32_t mPages = (uint32_t)(((mEnd - mBase) + 0x3fffULL) >> 14);
        if (mPages > 0 && mPages <= 4096U) {
            ctx->mStartVA = mStart;
            ctx->mPageBase = mBase;
            ctx->mHeadPad = (size_t)(mStart - mBase);
            ctx->mPageCount = mPages;
            ctx->mCache = calloc((size_t)mPages, 0x4000U);
            ctx->mPageState = calloc((size_t)mPages, 1U);
            if (!ctx->mCache || !ctx->mPageState) {
                free(ctx->mCache); ctx->mCache = NULL;
                free(ctx->mPageState); ctx->mPageState = NULL;
                ctx->mPageCount = 0;
            }
        }
    }
    return YES;
}

static uint32_t FFFindTypeDefAnyNS(const FFIL2CPPContext *ctx,
                                   const char *ns1,
                                   const char *ns2,
                                   const char *targetName) {
    if (!ctx || !targetName) return UINT32_MAX;
    uint32_t count = ctx->tdCount;
    char nmBuf[160] = {0}, nsBuf[160] = {0};
    for (uint32_t idx = 0; idx < count; ++idx) {
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, idx, u)) {
            if (ctx->tdCache && ctx->tdStartVA != 0 && ctx->tdStride > 0) {
                uint64_t va = ctx->tdStartVA + (uint64_t)idx * (uint64_t)ctx->tdStride;
                uint32_t p0 = (uint32_t)((va - ctx->tdPageBase) >> 14);
                uint32_t p1 = (uint32_t)(((va + ctx->tdStride - 1ULL) - ctx->tdPageBase) >> 14);
                if (p0 == p1 && p0 < ctx->tdPageCount && ctx->tdPageState[p0] == 2) {
                    uint64_t nextPageVA = ctx->tdPageBase + ((uint64_t)p0 + 1ULL) * 0x4000ULL;
                    if (nextPageVA > ctx->tdStartVA) {
                        uint32_t nextIdx = (uint32_t)((nextPageVA - ctx->tdStartVA) / (uint64_t)ctx->tdStride);
                        if (nextIdx > idx + 1U) idx = nextIdx - 1U;
                    }
                }
            }
            continue;
        }
        const char *nm = FFMetaCStr(ctx, u[0], nmBuf, sizeof(nmBuf));
        if (strcmp(nm, targetName) == 0) {
            const char *ns = FFMetaCStr(ctx, u[1], nsBuf, sizeof(nsBuf));
            if ((ns1 && strcmp(ns, ns1) == 0) || (ns2 && strcmp(ns, ns2) == 0)) {
                return idx;
            }
        }
    }
    return UINT32_MAX;
}

static uint32_t FFFindTypeDef(const FFIL2CPPContext *ctx, const char *targetNs, const char *targetName) {
    return FFFindTypeDefAnyNS(ctx, targetNs, NULL, targetName);
}

static uint32_t FFResolveTypeDefIndexFromIl2CppType(const FFIL2CPPContext *ctx, uint32_t typeIdx);

static BOOL FFReadIl2CppTypePtrInfo(const FFIL2CPPContext *ctx,
                                      uint64_t tp,
                                      uint32_t *outTType,
                                      uint32_t *outTypeDefIdx) {
    if (!ctx || (tp & (UINT64_C(1) << 55)) != 0) return NO;
    tp &= 0x0000ffffffffffffULL;
    if (tp < 0x100000000ULL || tp >= 0x0000800000000000ULL) return NO;
    struct __attribute__((packed)) {
        uint64_t dv;
        uint32_t attrs;
    } typeData = {0, 0};
    if (!FFProcMemReadRetry(tp, &typeData, sizeof(typeData))) return NO;
    uint32_t ttype = (typeData.attrs >> 16) & 0xffU;
    if (outTType) *outTType = ttype;
    if (outTypeDefIdx) {
        uint32_t tid = UINT32_MAX;
        if (ttype == 17 || ttype == 18) {
            uint64_t dv = typeData.dv & 0x0000ffffffffffffULL;
            if (dv < ctx->tdCount) {
                tid = (uint32_t)dv;
            } else if (ctx->tdStride > 0 && ctx->tdCount > 0) {
                uint64_t tdStart = ctx->tdStartVA ? ctx->tdStartVA : (ctx->metaBase + ctx->tdOff);
                uint64_t tdEnd = tdStart + (uint64_t)ctx->tdCount * (uint64_t)ctx->tdStride;
                if (dv >= tdStart && dv < tdEnd && ((dv - tdStart) % ctx->tdStride) == 0) {
                    tid = (uint32_t)((dv - tdStart) / ctx->tdStride);
                }
            }
        }
        *outTypeDefIdx = tid;
    }
    return YES;
}

static BOOL FFReadIl2CppTypeInfo(const FFIL2CPPContext *ctx,
                                   uint32_t typeIdx,
                                   uint32_t *outTType,
                                   uint32_t *outTypeDefIdx) {
    uint32_t typeCap = (ctx && ctx->typesCount > 0) ? ctx->typesCount : 500000U;
    if (!ctx || !ctx->typesTable || typeIdx == 0xffffffffU || typeIdx >= typeCap) return NO;
    uint64_t tp = 0;
    if (!FFProcReadU64Retry(ctx->typesTable + (uint64_t)typeIdx * 8ULL, &tp)) {
        return NO;
    }
    return FFReadIl2CppTypePtrInfo(ctx, tp, outTType, outTypeDefIdx);
}

static uint32_t FFResolveTypeDefIndexFromIl2CppType(const FFIL2CPPContext *ctx, uint32_t typeIdx) {
    uint32_t tid = UINT32_MAX;
    FFReadIl2CppTypeInfo(ctx, typeIdx, NULL, &tid);
    return tid;
}

static uint32_t FFFindFieldOffsetInType(const FFIL2CPPContext *ctx,
                                        uint32_t tid,
                                        const char *fieldName,
                                        uint32_t *outTypeIdx) {
    if (!ctx || tid >= ctx->tdCount || !fieldName) return UINT32_MAX;
    uint32_t u[24] = {0};
    if (!FFReadTypeDef(ctx, tid, u)) return UINT32_MAX;
    uint32_t fStart = u[8];
    uint32_t fCnt = u[17] & 0xffffU;
    if (fStart == 0xffffffffU || fCnt == 0) return UINT32_MAX;
    uint64_t foArr = 0;
    if (!FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)tid * 8ULL, &foArr) || !foArr) {
        return UINT32_MAX;
    }

    char fnBuf[160] = {0};
    for (uint32_t k = 0; k < fCnt; ++k) {
        uint32_t f[3] = {0};
        if (!FFReadFieldDef(ctx, fStart + k, f)) break;
        const char *fn = FFMetaCStr(ctx, f[0], fnBuf, sizeof(fnBuf));
        if (strcmp(fn, fieldName) == 0) {
            uint32_t foff = 0;
            if (!FFProcReadU32Retry(foArr + (uint64_t)k * 4ULL, &foff)) return UINT32_MAX;
            if (outTypeIdx) *outTypeIdx = f[1];
            return foff;
        }
    }
    return UINT32_MAX;
}

static uint32_t FFFindACMethodReturnTypeIdx(const FFIL2CPPContext *ctx,
                                            uint32_t tid,
                                            const char *methodName,
                                            int expectedArgc) {
    if (!ctx || !methodName) return UINT32_MAX;
    uint32_t curTid = tid;
    char mnBuf[160] = {0};
    for (int depth = 0; depth < 6 && curTid < ctx->tdCount; ++depth) {
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, curTid, u)) return UINT32_MAX;
        uint32_t mStart = u[9];
        uint32_t mCnt = u[16] & 0xffffU;
        if (mStart != 0xffffffffU && mCnt > 0) {
            for (uint32_t k = 0; k < mCnt; ++k) {
                uint32_t m[10] = {0};
                if (!FFReadMethodDef(ctx, mStart + k, m)) break;
                int pcnt = (int)((m[9] >> 16) & 0xffU);
                if (expectedArgc >= 0 && pcnt != expectedArgc) continue;
                uint32_t typeCap = (ctx->typesCount > 0) ? ctx->typesCount : 500000U;
                const char *mn = FFMetaCStr(ctx, m[0], mnBuf, sizeof(mnBuf));
                if (strcmp(mn, methodName) == 0 && m[2] < typeCap) {
                    return m[2]; // Il2CppMethodDefinition.returnType is m[2] (m[4] is genericContainerIndex!)
                }
            }
        }
        uint32_t nextTid = FFResolveTypeDefIndexFromIl2CppType(ctx, u[4]);
        if (nextTid == UINT32_MAX || nextTid == curTid) break;
        curTid = nextTid;
    }
    return UINT32_MAX;
}

static uint64_t FFFindACMethodAddr(const FFIL2CPPContext *ctx,
                                   uint64_t ufBase,
                                   uint32_t tid,
                                   const char *methodName,
                                   int expectedArgc);
static BOOL FFIsTypeFieldWithTType(const FFIL2CPPContext *ctx,
                                   uint32_t tid,
                                   uint32_t targetOff,
                                   uint32_t wantTType);

static uint64_t FFFindACMethodWithSlot(const FFIL2CPPContext *ctx,
                                       uint64_t ufBase,
                                       uint32_t tid,
                                       const char *methodName,
                                       int expectedArgc,
                                       uint32_t *outRetTypeIdx,
                                       uint32_t *outSlot) {
    if (!ctx || !ctx->assemblyCSharpMethodPtrs || !methodName) return 0;
    uint32_t curTid = tid;
    char mnBuf[160] = {0};
    for (int depth = 0; depth < 6 && curTid < ctx->tdCount; ++depth) {
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, curTid, u)) return 0;
        uint32_t mStart = u[9];
        uint32_t mCnt = u[16] & 0xffffU;
        if (mStart != 0xffffffffU && mCnt > 0) {
            for (uint32_t k = 0; k < mCnt; ++k) {
                uint32_t m[10] = {0};
                if (!FFReadMethodDef(ctx, mStart + k, m)) break;
                int pcnt = (int)((m[9] >> 16) & 0xffU);
                if (expectedArgc >= 0 && pcnt != expectedArgc) continue;
                const char *mn = FFMetaCStr(ctx, m[0], mnBuf, sizeof(mnBuf));
                if (strcmp(mn, methodName) == 0) {
                    uint32_t rid = m[7] & 0xffffffU;
                    if (rid >= 1 && rid <= ctx->assemblyCSharpMethodCount) {
                        uint64_t ptr = 0;
                        if (FFProcReadU64Retry(ctx->assemblyCSharpMethodPtrs + (uint64_t)(rid - 1) * 8ULL, &ptr)) {
                            if (ptr > 0 && ptr < 0x10000000ULL) ptr += ufBase;
                            if (ptr >= ufBase) {
                                if (outRetTypeIdx) *outRetTypeIdx = m[2];
                                if (outSlot) *outSlot = m[9] & 0xffffU;
                                return ptr;
                            }
                        }
                    }
                }
            }
        }
        uint32_t nextTid = FFResolveTypeDefIndexFromIl2CppType(ctx, u[4]);
        if (nextTid == UINT32_MAX || nextTid == curTid) break;
        curTid = nextTid;
    }
    return 0;
}

static uint32_t FFExtractSetterFieldOffset(uint64_t fnAddr, BOOL isByte) {
    if (!fnAddr) return 0;
    uint32_t insns[96] = {0};
    if (!FFProcMemReadRetry(fnAddr, insns, 64 * sizeof(uint32_t))) return 0;
    (void)FFProcMemReadRetry(fnAddr + 64 * sizeof(uint32_t), insns + 64, 32 * sizeof(uint32_t));
    uint32_t thisMask = (1U << 0);
    int maxBranchIdx = 0;
    for (int i = 0; i < 96; ++i) {
        uint32_t ins = insns[i];
        if (ins == 0 && i > maxBranchIdx) break;
        if (ins == 0xd65f03c0U) {
            if (i >= maxBranchIdx) break;
            continue;
        }
        if (i >= 4 && i > maxBranchIdx &&
            ((ins & 0xff8003ffU) == 0xd10003ffU || (ins & 0xffc07fffU) == 0xa9807bfdU)) {
            break;
        }
        if ((ins & 0xfc000000U) == 0x14000000U) {
            int32_t imm26 = (int32_t)(ins & 0x03ffffffU);
            if (imm26 & 0x02000000) imm26 -= 0x04000000;
            int tgt = i + imm26;
            if (imm26 > 0 && tgt < 96 && tgt > maxBranchIdx) maxBranchIdx = tgt;
            continue;
        }
        if ((ins & 0xff000010U) == 0x54000000U || (ins & 0x7e000000U) == 0x34000000U) {
            int32_t imm19 = (int32_t)((ins >> 5) & 0x7ffffU);
            if (imm19 & 0x40000) imm19 -= 0x80000;
            int tgt = i + imm19;
            if (imm19 > 0 && tgt < 96 && tgt > maxBranchIdx) maxBranchIdx = tgt;
            continue;
        }
        if ((ins & 0xffe0ffe0U) == 0xaa0003e0U) {
            uint32_t rd = ins & 0x1fU, rm = (ins >> 16) & 0x1fU;
            if (rd < 31) {
                if (rm < 31 && (thisMask & (1U << rm))) thisMask |= (1U << rd);
                else thisMask &= ~(1U << rd);
            }
            continue;
        }
        if ((ins & 0xfc000000U) == 0x94000000U) {
            thisMask &= ~0x0007ffffU;
            continue;
        }
        uint32_t rn = (ins >> 5) & 0x1fU;
        if (rn < 31 && (thisMask & (1U << rn))) {
            if (isByte && (ins & 0xffc00000U) == 0x39000000U) {
                uint32_t off = (ins >> 10) & 0xfffU;
                if (off >= 0x10 && off < 0x4000) return off;
            } else if (!isByte && (ins & 0xffc00000U) == 0xb9000000U) {
                uint32_t off = ((ins >> 10) & 0xfffU) * 4U;
                if (off >= 0x10 && off < 0x4000) return off;
            }
        }
    }
    return 0;
}

typedef struct {
    uint32_t typeStart;
    uint32_t typeEnd;
    uint64_t methodPtrs;
    uint32_t methodCount;
    BOOL isCoreUnity;
} FFCodeGenImg;

typedef struct {
    uint8_t  mode; // 1=this+off, 2=this+ptr->off, 3=staticTI->off
    uint32_t ptrOff;
    uint32_t vecOff;
    uint64_t staticTiRVA;
    BOOL     usedIFix;
    uint32_t ifixId;
    BOOL     hasIfixId;
} FFVec4GadgetInfo;

static BOOL FFIsMethodInitStubSpan(const uint32_t *insns, int startIdx, int endIdx) {
    if (!insns || startIdx < 0 || endIdx <= startIdx + 1 || (endIdx - startIdx) > 28) return NO;
    uint32_t last = insns[endIdx - 1];
    BOOL lastIsFlagStore = ((last & 0xffc00000U) == 0x39000000U || // strb
                            (last & 0xfffffc00U) == 0x089ffc00U || // stlrb
                            (last & 0xffc00000U) == 0xb9000000U);  // str w
    if (!lastIsFlagStore) return NO;
    BOOL sawBL = NO;
    for (int k = startIdx; k < endIdx - 1; ++k) {
        uint32_t w = insns[k];
        if ((w & 0xfc000000U) == 0x94000000U) { sawBL = YES; continue; } // bl
        if ((w & 0x9f000000U) == 0x90000000U || (w & 0x9f000000U) == 0x10000000U) continue; // adrp / adr
        if ((w & 0x7f800000U) == 0x11000000U) continue; // add w/x, #imm12
        if ((w & 0x7f800000U) == 0x52800000U || (w & 0x7f800000U) == 0x72800000U) continue; // movz / movk
        if ((w & 0x7fe0ffe0U) == 0x2a0003e0U) continue; // mov w/x
        if ((w & 0xffc00000U) == 0x39000000U || (w & 0xfffffc00U) == 0x089ffc00U) continue; // strb / stlrb
        if (w == 0xd503201fU) continue; // nop
        return NO;
    }
    return sawBL;
}

static BOOL FFTryDecodeVec4GetterGadgetEx(uint64_t fnAddr,
                                          const FFMachORanges *mr,
                                          uint64_t isPatchedFn,
                                          uint64_t hintTiRVA,
                                          uint64_t hintClsPtr,
                                          uint32_t *outFailInsn,
                                          int *outFailIdx,
                                          FFVec4GadgetInfo *outInfo) {
    if (outFailInsn) *outFailInsn = 0;
    if (outFailIdx) *outFailIdx = -1;
    if (!fnAddr || !mr || !outInfo) return NO;
    memset(outInfo, 0, sizeof(*outInfo));
    enum { MAX_INSNS = 96 };
    uint32_t insns[MAX_INSNS] = {0};
    if (!FFProcMemReadRetry(fnAddr, insns, 32 * sizeof(uint32_t))) return NO;
    int maxReadInsns = 32;
    if (FFProcMemReadRetry(fnAddr + 32 * sizeof(uint32_t), insns + 32, (MAX_INSNS - 32) * sizeof(uint32_t))) {
        maxReadInsns = MAX_INSNS;
    }

    // Fast reject if clearly empty/invalid
    if (insns[0] == 0) return NO;

    enum { R_NONE = 0, R_THIS = 1, R_SUBPTR = 2, R_TI_ADDR = 3, R_TI_CLS = 4, R_SF = 5 };
    uint8_t  rKind[32] = {0};
    int32_t  rOff[32] = {0};
    uint32_t rPtrOff[32] = {0};
    uint64_t rTI[32] = {0};
    rKind[0] = R_THIS;

    enum { S_NONE = 0, S_THIS = 1, S_SUBPTR = 2, S_STATIC = 3 };
    uint8_t  wKind[32] = {0};
    int32_t  wOff[32] = {0};
    uint32_t wPtrOff[32] = {0};
    uint64_t wTI[32] = {0};

    // Upper 32-bit float lane when a 64-bit load (`ldr xD` / `ldur xD` / `ldp x`) loads two contiguous floats
    uint8_t  wHiKind[32] = {0};
    int32_t  wHiOff[32] = {0};
    uint32_t wHiPtrOff[32] = {0};
    uint64_t wHiTI[32] = {0};

    uint32_t rFlagReg = 31;
    uint32_t rFlagVal = 0;
    BOOL     rFlagReady = NO;
    BOOL     rFlagIsMethodInit = NO;

    uint8_t  wImmValid[32] = {0};
    uint32_t wImmVal[32] = {0};

    // Track 4 float lanes (v0..v31 x 4) and 32 SP spill slots (0..124B)
    uint8_t  sKind[32][4] = {{0}};
    int32_t  sOff[32][4] = {{0}};
    uint32_t sPtrOff[32][4] = {{0}};
    uint64_t sTI[32][4] = {{0}};

    uint8_t  spKind[32][4] = {{0}};
    int32_t  spOff[32][4] = {{0}};
    uint32_t spPtrOff[32][4] = {{0}};
    uint64_t spTI[32][4] = {{0}};

    BOOL usedIFix = NO;
    uint32_t ifixId = 0;
    BOOL hasIfixId = NO;
    BOOL usedColdMetaInit = NO;
    int tailHops = 0;
    uint64_t curFnBase = fnAddr;

    uint64_t lowerData = (mr->dataStart && mr->dataConstStart)
        ? MIN(mr->dataStart, mr->dataConstStart)
        : (mr->dataStart ? mr->dataStart : mr->dataConstStart);
    uint64_t upperData = MAX(mr->dataEnd, mr->dataConstEnd);

    #define FF_FAIL_VEC4(idx_, ins_) do { \
        if (outFailIdx) *outFailIdx = (idx_); \
        if (outFailInsn) *outFailInsn = (ins_); \
        return NO; \
    } while (0)

    for (int i = 0; i < maxReadInsns; ++i) {
        uint32_t ins = insns[i];
        uint64_t pc = curFnBase + (uint64_t)i * 4ULL;
        if (ins == 0) FF_FAIL_VEC4(i, ins);

        // ret / retaa / retab
        if (ins == 0xd65f03c0U || ins == 0xd65f0fffU || ins == 0xd65f0bffU) {
            if (sKind[0][0] == S_NONE) FF_FAIL_VEC4(i, ins);
            for (int k = 1; k < 4; ++k) {
                if (sKind[k][0] != sKind[0][0] || sPtrOff[k][0] != sPtrOff[0][0] || sTI[k][0] != sTI[0][0]) {
                    FF_FAIL_VEC4(i, ins);
                }
                if (sOff[k][0] != sOff[0][0] + k * 4) FF_FAIL_VEC4(i, ins);
            }
            int32_t minVecOff = (sKind[0][0] == S_STATIC) ? 0 : 0x10;
            if (sOff[0][0] < minVecOff || sOff[0][0] > 0x2000) FF_FAIL_VEC4(i, ins);
            outInfo->mode = sKind[0][0];
            outInfo->ptrOff = sPtrOff[0][0];
            outInfo->vecOff = (uint32_t)sOff[0][0];
            outInfo->usedIFix = usedIFix;
            outInfo->ifixId = ifixId;
            outInfo->hasIfixId = hasIfixId;
            if (sKind[0][0] == S_STATIC) {
                if (sTI[0][0] < mr->ufBase) FF_FAIL_VEC4(i, ins);
                outInfo->staticTiRVA = sTI[0][0] - mr->ufBase;
            }
            return YES;
        }

        // Ignore HINT / NOP / BTI / PACIASP / AUTIASP / PACIBSP / AUTIBSP
        if ((ins & 0xfffff01fU) == 0xd503201fU ||
            ins == 0xd50323bfU || ins == 0xd50323ffU ||
            ins == 0xd503237fU || ins == 0xd503233fU) continue;

        // Stack pointer setup / frame save & restore: sub/add sp, sp, #imm; add x29, sp, #imm
        if ((ins & 0xff8003ffU) == 0xd10003ffU || (ins & 0xff8003ffU) == 0x910003ffU ||
            (ins & 0xff8003ffU) == 0x910003fdU) {
            continue;
        }
        // GPR stp/ldp/str/ldr on SP (use 0xffc00000U mask on stp/ldp so negative imm7 prologues match!)
        if (((ins & 0xffc00000U) == 0xa9800000U || (ins & 0xffc00000U) == 0xa9000000U ||
             (ins & 0xffc00000U) == 0xa8c00000U || (ins & 0xffc00000U) == 0xa9400000U ||
             (ins & 0xffc00000U) == 0xf9000000U || (ins & 0xffc00000U) == 0xf9400000U ||
             (ins & 0xffc00000U) == 0xb9000000U || (ins & 0xffc00000U) == 0xb9400000U) &&
            ((ins >> 5) & 0x1fU) == 31U) {
            continue;
        }

        // SIMD spills/reloads on SP (rn == 31): str/ldr q/d/s and stp/ldp d/q
        if (((ins >> 5) & 0x1fU) == 31U) {
            if ((ins & 0xffc00000U) == 0x3d800000U) { // str qT, [sp, #uimm*16]
                uint32_t rt = ins & 0x1fU, slot = ((ins >> 10) & 0xfffU) * 4U;
                if (slot < 32) {
                    for (int l = 0; l < 4; ++l) {
                        spKind[slot + l][0] = sKind[rt][l]; spOff[slot + l][0] = sOff[rt][l];
                        spPtrOff[slot + l][0] = sPtrOff[rt][l]; spTI[slot + l][0] = sTI[rt][l];
                    }
                }
                continue;
            }
            if ((ins & 0xffc00000U) == 0x3dc00000U) { // ldr qT, [sp, #uimm*16]
                uint32_t rt = ins & 0x1fU, slot = ((ins >> 10) & 0xfffU) * 4U;
                for (int l = 0; l < 4; ++l) {
                    if (slot < 32) {
                        sKind[rt][l] = spKind[slot + l][0]; sOff[rt][l] = spOff[slot + l][0];
                        sPtrOff[rt][l] = spPtrOff[slot + l][0]; sTI[rt][l] = spTI[slot + l][0];
                    } else {
                        sKind[rt][l] = S_NONE;
                    }
                }
                continue;
            }
            if ((ins & 0xffc00000U) == 0xfd000000U) { // str dT, [sp, #uimm*8]
                uint32_t rt = ins & 0x1fU, slot = ((ins >> 10) & 0xfffU) * 2U;
                if (slot + 1 < 32) {
                    for (int l = 0; l < 2; ++l) {
                        spKind[slot + l][0] = sKind[rt][l]; spOff[slot + l][0] = sOff[rt][l];
                        spPtrOff[slot + l][0] = sPtrOff[rt][l]; spTI[slot + l][0] = sTI[rt][l];
                    }
                }
                continue;
            }
            if ((ins & 0xffc00000U) == 0xfd400000U) { // ldr dT, [sp, #uimm*8]
                uint32_t rt = ins & 0x1fU, slot = ((ins >> 10) & 0xfffU) * 2U;
                for (int l = 0; l < 2; ++l) {
                    if (slot + 1 < 32) {
                        sKind[rt][l] = spKind[slot + l][0]; sOff[rt][l] = spOff[slot + l][0];
                        sPtrOff[rt][l] = spPtrOff[slot + l][0]; sTI[rt][l] = spTI[slot + l][0];
                    } else {
                        sKind[rt][l] = S_NONE;
                    }
                }
                sKind[rt][2] = sKind[rt][3] = S_NONE;
                continue;
            }
            if ((ins & 0xffc00000U) == 0xbd000000U) { // str sT, [sp, #uimm*4]
                uint32_t rt = ins & 0x1fU, slot = (ins >> 10) & 0xfffU;
                if (slot < 32) {
                    spKind[slot][0] = sKind[rt][0]; spOff[slot][0] = sOff[rt][0];
                    spPtrOff[slot][0] = sPtrOff[rt][0]; spTI[slot][0] = sTI[rt][0];
                }
                continue;
            }
            if ((ins & 0xffc00000U) == 0xbd400000U) { // ldr sT, [sp, #uimm*4]
                uint32_t rt = ins & 0x1fU, slot = (ins >> 10) & 0xfffU;
                if (slot < 32) {
                    sKind[rt][0] = spKind[slot][0]; sOff[rt][0] = spOff[slot][0];
                    sPtrOff[rt][0] = spPtrOff[slot][0]; sTI[rt][0] = spTI[slot][0];
                } else {
                    sKind[rt][0] = S_NONE;
                }
                sKind[rt][1] = sKind[rt][2] = sKind[rt][3] = S_NONE;
                continue;
            }
            if ((ins & 0xffc00000U) == 0x6d000000U || (ins & 0xffc00000U) == 0x6d800000U ||
                (ins & 0xffc00000U) == 0x6cc00000U || (ins & 0xffc00000U) == 0x6d400000U ||
                (ins & 0xffc00000U) == 0xad000000U || (ins & 0xffc00000U) == 0xad800000U ||
                (ins & 0xffc00000U) == 0xacc00000U || (ins & 0xffc00000U) == 0xad400000U) {
                continue;
            }
        }

        // Allow only verified IFix.IsPatched prologue or known cold metadata-init (when hintClsPtr supplied)
        if ((ins & 0xfc000000U) == 0x94000000U) {
            uint64_t blTgt = 0;
            if (isPatchedFn && (i + 1) < maxReadInsns &&
                FFDecodeBL(pc, ins, &blTgt) && blTgt == isPatchedFn) {
                uint32_t nxt = insns[i + 1];
                int brTgt = -1;
                if ((nxt & 0xff00001fU) == 0x34000000U) { // cbz w0
                    int32_t imm19 = (int32_t)((nxt >> 5) & 0x7ffffU);
                    if (imm19 & 0x40000) imm19 -= 0x80000;
                    brTgt = (i + 1) + imm19;
                } else if ((nxt & 0xfff8001fU) == 0x36000000U) { // tbz w0, #0
                    int32_t imm14 = (int32_t)((nxt >> 5) & 0x3fffU);
                    if (imm14 & 0x2000) imm14 -= 0x4000;
                    brTgt = (i + 1) + imm14;
                }
                if (brTgt > (i + 1) && brTgt < maxReadInsns) {
                    usedIFix = YES;
                    if (wImmValid[0]) {
                        ifixId = wImmVal[0];
                        hasIfixId = YES;
                    }
                    for (int r = 0; r <= 18; ++r) { rKind[r] = R_NONE; wKind[r] = S_NONE; wHiKind[r] = S_NONE; wImmValid[r] = 0; }
                    rFlagReady = NO;
                    rFlagIsMethodInit = NO;
                    i = brTgt - 1;
                    continue;
                }
            }
            if (hintClsPtr != 0 && hintTiRVA != 0 && !usedColdMetaInit &&
                rKind[0] == R_TI_ADDR && FFDecodeBL(pc, ins, &blTgt) &&
                blTgt >= mr->textStart && blTgt < mr->textEnd) {
                usedColdMetaInit = YES;
                for (int r = 0; r <= 18; ++r) { rKind[r] = R_NONE; wKind[r] = S_NONE; wHiKind[r] = S_NONE; wImmValid[r] = 0; }
                rFlagReady = NO;
                rFlagIsMethodInit = NO;
                continue;
            }
            FF_FAIL_VEC4(i, ins);
        }
        // Disallow any BLR / BR
        if ((ins & 0xfffffc1fU) == 0xd63f0000U || (ins & 0xfffffc1fU) == 0xd61f0000U) {
            FF_FAIL_VEC4(i, ins);
        }

        // Unconditional forward branch b #imm26 (or single tail-thunk hop at entry)
        if ((ins & 0xfc000000U) == 0x14000000U) {
            int32_t imm26 = (int32_t)(ins & 0x03ffffffU);
            if (imm26 & 0x02000000) imm26 -= 0x04000000;
            int tgt = i + imm26;
            if (imm26 > 0 && tgt < maxReadInsns) {
                i = tgt - 1;
                continue;
            }
            if (i <= 2 && tailHops == 0) {
                uint64_t nextFn = (uint64_t)((int64_t)pc + (int64_t)imm26 * 4LL);
                if (nextFn >= mr->textStart && nextFn < mr->textEnd &&
                    FFProcMemReadRetry(nextFn, insns, 32 * sizeof(uint32_t))) {
                    tailHops++;
                    curFnBase = nextFn;
                    maxReadInsns = FFProcMemReadRetry(nextFn + 32 * sizeof(uint32_t),
                                                      insns + 32, (MAX_INSNS - 32) * sizeof(uint32_t))
                        ? MAX_INSNS : 32;
                    i = -1;
                    continue;
                }
            }
            FF_FAIL_VEC4(i, ins);
        }

        // movz / movk / movn wD/xD, #imm (tracks constant 32-bit IFix IDs > 65535)
        if ((ins & 0x7f800000U) == 0x52800000U ||
            (ins & 0x7f800000U) == 0x72800000U ||
            (ins & 0x7f800000U) == 0x12800000U) {
            uint32_t rd = ins & 0x1fU;
            if (rd < 31) {
                uint32_t imm16 = (ins >> 5) & 0xffffU;
                uint32_t hw = (ins >> 21) & 3U;
                uint32_t op = ins & 0x7f800000U;
                if (op == 0x52800000U) { // movz
                    wImmValid[rd] = (hw <= 1U) ? 1U : 0U;
                    wImmVal[rd] = (hw <= 1U) ? (imm16 << (hw * 16U)) : 0U;
                } else if (op == 0x72800000U) { // movk
                    if (wImmValid[rd] && hw <= 1U) {
                        uint32_t shift = hw * 16U;
                        wImmVal[rd] = (wImmVal[rd] & ~(0xffffU << shift)) | (imm16 << shift);
                    } else if (hw > 1U) {
                        wImmValid[rd] = 0U;
                    }
                } else { // movn
                    wImmValid[rd] = (hw <= 1U) ? 1U : 0U;
                    wImmVal[rd] = (hw <= 1U) ? ~(imm16 << (hw * 16U)) : 0U;
                }
                rKind[rd] = R_NONE; rOff[rd] = 0; rPtrOff[rd] = 0; rTI[rd] = 0;
                wKind[rd] = S_NONE; wHiKind[rd] = S_NONE;
            }
            continue;
        }

        // 32-bit add/sub wD, wN, #imm12 (compiler-folded IFix ID offsets e.g. `add w0, w20, #6`)
        if ((ins & 0xff800000U) == 0x11000000U || (ins & 0xff800000U) == 0x51000000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            uint32_t imm12 = (ins >> 10) & 0xfffU;
            if ((ins & (1U << 22)) != 0) imm12 <<= 12;
            BOOL isSub = ((ins & 0xff800000U) == 0x51000000U);
            if (rd < 31U) {
                rKind[rd] = R_NONE; rOff[rd] = 0; rPtrOff[rd] = 0; rTI[rd] = 0;
                wKind[rd] = S_NONE; wHiKind[rd] = S_NONE;
                if (rn < 31U && wImmValid[rn]) {
                    wImmValid[rd] = 1U;
                    wImmVal[rd] = isSub ? (wImmVal[rn] - imm12) : (wImmVal[rn] + imm12);
                } else {
                    wImmValid[rd] = 0U;
                }
            }
            continue;
        }

        // adr xD, #imm21 (used for near static TypeInfo / s_Il2CppMethodInitialized)
        if ((ins & 0x9f000000U) == 0x10000000U) {
            uint32_t rd = ins & 0x1fU;
            if (rd < 31) {
                int64_t imm = (int64_t)(((uint64_t)((ins >> 5) & 0x7ffffU) << 2) | ((ins >> 29) & 0x3U));
                if (imm & (1LL << 20)) imm -= (1LL << 21);
                rKind[rd] = R_TI_ADDR;
                rTI[rd] = (uint64_t)((int64_t)pc + imm);
                rOff[rd] = 0;
                rPtrOff[rd] = 0;
                wKind[rd] = S_NONE;
                wHiKind[rd] = S_NONE;
            }
            continue;
        }

        // adrp xD, #page
        if ((ins & 0x9f000000U) == 0x90000000U) {
            uint32_t rd = ins & 0x1fU;
            if (rd < 31) {
                int64_t imm = (int64_t)(((uint64_t)((ins >> 5) & 0x7ffffU) << 2) | ((ins >> 29) & 0x3U));
                if (imm & (1LL << 20)) imm -= (1LL << 21);
                rKind[rd] = R_TI_ADDR;
                rTI[rd] = (pc & ~0xfffULL) + (uint64_t)(imm << 12);
                rOff[rd] = 0;
                rPtrOff[rd] = 0;
                wKind[rd] = S_NONE;
                wHiKind[rd] = S_NONE;
            }
            continue;
        }

        // add xD, xN, #imm12
        if ((ins & 0xff800000U) == 0x91000000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            uint32_t imm12 = (ins >> 10) & 0xfffU;
            if ((ins & (1U << 22)) != 0) imm12 <<= 12;
            if (rd < 31 && rn < 31) {
                wKind[rd] = S_NONE; wHiKind[rd] = S_NONE;
                if (rKind[rn] == R_TI_ADDR) {
                    rKind[rd] = R_TI_ADDR;
                    rTI[rd] = rTI[rn] + imm12;
                    rOff[rd] = 0;
                } else if (rKind[rn] == R_THIS || rKind[rn] == R_SF || rKind[rn] == R_SUBPTR || rKind[rn] == R_TI_CLS) {
                    rKind[rd] = rKind[rn];
                    rOff[rd] = rOff[rn] + (int32_t)imm12;
                    rPtrOff[rd] = rPtrOff[rn];
                    rTI[rd] = rTI[rn];
                } else {
                    rKind[rd] = R_NONE;
                }
            }
            continue;
        }

        // mov xD, xM (orr xD, xzr, xM)
        if ((ins & 0xffe0ffe0U) == 0xaa0003e0U) {
            uint32_t rd = ins & 0x1fU, rm = (ins >> 16) & 0x1fU;
            if (rd < 31) {
                if (rm < 31) {
                    rKind[rd] = rKind[rm]; rOff[rd] = rOff[rm]; rPtrOff[rd] = rPtrOff[rm]; rTI[rd] = rTI[rm];
                    wKind[rd] = wKind[rm]; wOff[rd] = wOff[rm]; wPtrOff[rd] = wPtrOff[rm]; wTI[rd] = wTI[rm];
                    wHiKind[rd] = wHiKind[rm]; wHiOff[rd] = wHiOff[rm]; wHiPtrOff[rd] = wHiPtrOff[rm]; wHiTI[rd] = wHiTI[rm];
                } else {
                    rKind[rd] = R_NONE;
                    wKind[rd] = S_NONE;
                    wHiKind[rd] = S_NONE;
                }
            }
            continue;
        }

        // mov wD, wM (orr wD, wzr, wM)
        if ((ins & 0xffe0ffe0U) == 0x2a0003e0U) {
            uint32_t rd = ins & 0x1fU, rm = (ins >> 16) & 0x1fU;
            if (rd < 31) {
                rKind[rd] = R_NONE;
                wHiKind[rd] = S_NONE;
                if (rm < 31) {
                    wKind[rd] = wKind[rm]; wOff[rd] = wOff[rm]; wPtrOff[rd] = wPtrOff[rm]; wTI[rd] = wTI[rm];
                    wImmValid[rd] = wImmValid[rm]; wImmVal[rd] = wImmVal[rm];
                } else {
                    wKind[rd] = S_NONE;
                    wImmValid[rd] = 1U; wImmVal[rd] = 0U;
                }
            }
            continue;
        }

        // lsr xD, xS, #32 / ubfx xD, xS, #32, #32 (extract upper 32-bit float from 64-bit load)
        if ((ins & 0xfffffc00U) == 0xd360fc00U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            if (rd < 31 && rn < 31) {
                rKind[rd] = R_NONE;
                wKind[rd] = wHiKind[rn]; wOff[rd] = wHiOff[rn]; wPtrOff[rd] = wHiPtrOff[rn]; wTI[rd] = wHiTI[rn];
                wHiKind[rd] = S_NONE;
            }
            continue;
        }

        // ldp xT1, xT2, [xN, #simm7*8] (from R_THIS / R_SUBPTR / R_SF -> two 64-bit pairs of 32-bit floats)
        if ((ins & 0xffc00000U) == 0xa9400000U) {
            uint32_t rt1 = ins & 0x1fU, rn = (ins >> 5) & 0x1fU, rt2 = (ins >> 10) & 0x1fU;
            int32_t simm7 = (int32_t)((ins >> 15) & 0x7fU);
            if (simm7 & 0x40) simm7 -= 0x80;
            int32_t off = simm7 * 8;
            if (rn < 31 && (rKind[rn] == R_THIS || rKind[rn] == R_SUBPTR || rKind[rn] == R_SF)) {
                uint8_t k = (rKind[rn] == R_THIS) ? S_THIS : ((rKind[rn] == R_SUBPTR) ? S_SUBPTR : S_STATIC);
                if (rt1 < 31) {
                    rKind[rt1] = R_NONE;
                    wKind[rt1] = k; wPtrOff[rt1] = rPtrOff[rn]; wTI[rt1] = rTI[rn]; wOff[rt1] = rOff[rn] + off;
                    wHiKind[rt1] = k; wHiPtrOff[rt1] = rPtrOff[rn]; wHiTI[rt1] = rTI[rn]; wHiOff[rt1] = rOff[rn] + off + 4;
                }
                if (rt2 < 31) {
                    rKind[rt2] = R_NONE;
                    wKind[rt2] = k; wPtrOff[rt2] = rPtrOff[rn]; wTI[rt2] = rTI[rn]; wOff[rt2] = rOff[rn] + off + 8;
                    wHiKind[rt2] = k; wHiPtrOff[rt2] = rPtrOff[rn]; wHiTI[rt2] = rTI[rn]; wHiOff[rt2] = rOff[rn] + off + 12;
                }
                continue;
            }
            FF_FAIL_VEC4(i, ins);
        }

        // ldr xD, [xN, #uimm*8] OR ldur xD, [xN, #simm9]
        if ((ins & 0xffc00000U) == 0xf9400000U || (ins & 0xffe00c00U) == 0xf8400000U) {
            BOOL isUnscaled = ((ins & 0xffe00c00U) == 0xf8400000U);
            uint32_t rt = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int32_t imm = 0;
            if (isUnscaled) {
                imm = (int32_t)((ins >> 12) & 0x1ffU);
                if (imm & 0x100) imm -= 0x200;
            } else {
                imm = (int32_t)(((ins >> 10) & 0xfffU) * 8U);
            }
            if (rt < 31 && rn < 31) {
                wKind[rt] = S_NONE;
                wHiKind[rt] = S_NONE;
                if (rKind[rn] == R_TI_ADDR && imm >= 0) {
                    uint64_t slot = rTI[rn] + (uint64_t)imm;
                    uint64_t clsPtr = 0;
                    if (slot >= lowerData && slot < upperData &&
                        FFProcMemReadRetry(slot, &clsPtr, sizeof(clsPtr))) {
                        clsPtr &= 0x0000ffffffffffffULL;
                        if (clsPtr >= 0x100000000ULL && clsPtr < 0x0000800000000000ULL) {
                            rKind[rt] = R_TI_CLS;
                            rTI[rt] = slot;
                            rOff[rt] = 0;
                        } else if (usedColdMetaInit && hintClsPtr != 0 && hintTiRVA != 0) {
                            rKind[rt] = R_TI_CLS;
                            rTI[rt] = mr->ufBase + hintTiRVA;
                            rOff[rt] = 0;
                        } else {
                            rKind[rt] = R_NONE;
                        }
                    } else {
                        rKind[rt] = R_NONE;
                    }
                } else if (rKind[rn] == R_TI_CLS && (uint32_t)(rOff[rn] + imm) == 0xb8U) {
                    rKind[rt] = R_SF;
                    rTI[rt] = rTI[rn];
                    rOff[rt] = 0;
                } else if (rKind[rn] == R_THIS) {
                    int32_t eoff = rOff[rn] + imm;
                    if (eoff >= 0x10 && eoff < 0x1000) {
                        rKind[rt] = R_SUBPTR;
                        rPtrOff[rt] = (uint32_t)eoff;
                        rOff[rt] = 0;
                    } else {
                        rKind[rt] = R_NONE;
                    }
                    wKind[rt] = S_THIS; wPtrOff[rt] = 0; wTI[rt] = 0; wOff[rt] = eoff;
                    wHiKind[rt] = S_THIS; wHiPtrOff[rt] = 0; wHiTI[rt] = 0; wHiOff[rt] = eoff + 4;
                } else if (rKind[rn] == R_SUBPTR || rKind[rn] == R_SF) {
                    uint8_t k = (rKind[rn] == R_SUBPTR) ? S_SUBPTR : S_STATIC;
                    int32_t eoff = rOff[rn] + imm;
                    rKind[rt] = R_NONE;
                    wKind[rt] = k; wPtrOff[rt] = rPtrOff[rn]; wTI[rt] = rTI[rn]; wOff[rt] = eoff;
                    wHiKind[rt] = k; wHiPtrOff[rt] = rPtrOff[rn]; wHiTI[rt] = rTI[rn]; wHiOff[rt] = eoff + 4;
                } else {
                    rKind[rt] = R_NONE;
                }
            }
            continue;
        }

        // ldrb/ldr wD, [xN, #imm] AND ldar/ldarb/ldapr/ldaprb wD, [xN]
        if ((ins & 0xffc00000U) == 0x39400000U || (ins & 0xffc00000U) == 0xb9400000U ||
            (ins & 0xfffffc00U) == 0x88dffc00U || (ins & 0xfffffc00U) == 0x08dffc00U ||
            (ins & 0xfffffc00U) == 0xb8bfc000U || (ins & 0xfffffc00U) == 0x38bfc000U) {
            BOOL isAcquire = ((ins & 0x3f000000U) == 0x08000000U || (ins & 0x3f000000U) == 0x38000000U) &&
                             ((ins & 0xff000000U) != 0x39000000U && (ins & 0xff000000U) != 0xb9000000U);
            BOOL isByte = isAcquire
                ? (((ins >> 30) & 3U) == 0U)
                : ((ins & 0xffc00000U) == 0x39400000U);
            uint32_t rt = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int32_t imm = isAcquire ? 0 : (int32_t)(((ins >> 10) & 0xfffU) * (isByte ? 1U : 4U));
            if (rt < 31 && rn < 31) {
                rKind[rt] = R_NONE;
                wKind[rt] = S_NONE;
                wHiKind[rt] = S_NONE;
                int32_t effImm = rOff[rn] + imm;
                if (rKind[rn] == R_TI_CLS && effImm >= 0x80 && effImm < 0x200) {
                    uint64_t clsPtr = 0;
                    uint32_t flagVal = 0;
                    rFlagReg = rt;
                    rFlagVal = 0;
                    rFlagReady = NO;
                    rFlagIsMethodInit = NO;
                    if (FFProcMemReadRetry(rTI[rn], &clsPtr, sizeof(clsPtr))) {
                        clsPtr &= 0x0000ffffffffffffULL;
                        if (clsPtr >= 0x100000000ULL && clsPtr < 0x0000800000000000ULL &&
                            FFProcMemReadRetry(clsPtr + (uint64_t)effImm, &flagVal, isByte ? 1U : 4U)) {
                            rFlagVal = flagVal;
                            rFlagReady = YES;
                        }
                    }
                } else if (rKind[rn] == R_TI_ADDR && imm >= 0) {
                    // IL2CPP `s_Il2CppMethodInitialized` guard (1B or 4B) before `bl il2cpp_codegen_initialize_runtime_metadata`
                    uint64_t flagAddr = rTI[rn] + (uint64_t)imm;
                    uint32_t flagVal = 0;
                    rFlagReg = rt;
                    rFlagVal = 0;
                    rFlagReady = NO;
                    rFlagIsMethodInit = YES;
                    if (flagAddr >= lowerData && flagAddr < upperData &&
                        FFProcMemReadRetry(flagAddr, &flagVal, isByte ? 1U : 4U)) {
                        rFlagVal = flagVal;
                        rFlagReady = YES;
                    }
                } else if (!isByte && (rKind[rn] == R_THIS || rKind[rn] == R_SUBPTR || rKind[rn] == R_SF)) {
                    wKind[rt] = (rKind[rn] == R_THIS) ? S_THIS : ((rKind[rn] == R_SUBPTR) ? S_SUBPTR : S_STATIC);
                    wPtrOff[rt] = rPtrOff[rn];
                    wTI[rt] = rTI[rn];
                    wOff[rt] = effImm;
                }
                wImmValid[rt] = 0U;
            }
            continue;
        }

        // Allow writing initialized flag byte back only when cold init fallback is active
        if (usedColdMetaInit && ((ins & 0xffc00000U) == 0x39000000U || (ins & 0xfffffc00U) == 0x089ffc00U)) {
            uint32_t rn = (ins >> 5) & 0x1fU;
            if (rn < 31 && rKind[rn] == R_TI_ADDR) {
                continue;
            }
        }

        // cbz / cbnz wT/xT, #imm19 (evaluate live TypeInfo/method-init flags & 64-bit non-null object guards!)
        if ((ins & 0x7e000000U) == 0x34000000U) {
            uint32_t rt = ins & 0x1fU;
            BOOL is64 = ((ins & 0x80000000U) != 0);
            BOOL isNZ = ((ins >> 24) & 1U) != 0;
            int32_t imm19 = (int32_t)((ins >> 5) & 0x7ffffU);
            if (imm19 & 0x40000) imm19 -= 0x80000;
            int tgt = i + imm19;
            if (rt == rFlagReg && rFlagReady) {
                BOOL taken = isNZ ? (rFlagVal != 0) : (rFlagVal == 0);
                // Cold per-method s_Il2CppMethodInitialized==0 guard: skip pure init stub so already-initialized class TypeInfo still decodes
                if (!taken && isNZ && rFlagIsMethodInit && imm19 > 1 && tgt < maxReadInsns &&
                    FFIsMethodInitStubSpan(insns, i + 1, tgt)) {
                    taken = YES;
                }
                rFlagReady = NO;
                rFlagIsMethodInit = NO;
                if (taken) {
                    if (imm19 <= 0 || tgt >= maxReadInsns) FF_FAIL_VEC4(i, ins);
                    i = tgt - 1;
                }
                continue;
            }
            if (is64 && rt < 31U &&
                (rKind[rt] == R_THIS || rKind[rt] == R_SUBPTR || rKind[rt] == R_SF || rKind[rt] == R_TI_CLS)) {
                if (!isNZ) {
                    // cbz xPtr, throw_nre -> pointer is verified non-null at runtime -> fall through
                    continue;
                } else if (imm19 > 0 && tgt < maxReadInsns) {
                    // cbnz xPtr, body -> pointer is verified non-null at runtime -> branch to body
                    i = tgt - 1;
                    continue;
                }
            }
            FF_FAIL_VEC4(i, ins);
        }

        // tbz / tbnz wT, #bit, #imm14 (evaluate live TypeInfo/method-init bit guard!)
        if ((ins & 0x7e000000U) == 0x36000000U) {
            uint32_t rt = ins & 0x1fU;
            BOOL isNZ = ((ins >> 24) & 1U) != 0;
            uint32_t bit = (((ins >> 31) & 1U) << 5) | ((ins >> 19) & 0x1fU);
            int32_t imm14 = (int32_t)((ins >> 5) & 0x3fffU);
            if (imm14 & 0x2000) imm14 -= 0x4000;
            int tgt = i + imm14;
            if (rt == rFlagReg && rFlagReady && bit < 32U) {
                uint32_t bval = (rFlagVal >> bit) & 1U;
                BOOL taken = isNZ ? (bval != 0) : (bval == 0);
                if (!taken && isNZ && bit == 0U && rFlagIsMethodInit && imm14 > 1 && tgt < maxReadInsns &&
                    FFIsMethodInitStubSpan(insns, i + 1, tgt)) {
                    taken = YES;
                }
                rFlagReady = NO;
                rFlagIsMethodInit = NO;
                if (taken) {
                    if (imm14 <= 0 || tgt >= maxReadInsns) FF_FAIL_VEC4(i, ins);
                    i = tgt - 1;
                }
                continue;
            }
            FF_FAIL_VEC4(i, ins);
        }

        // cmp wN, #0 (subs wzr, wN, #0) or tst wN, #1 (ands wzr, wN, #1) followed by b.eq / b.ne
        if (((ins & 0xfffffc1fU) == 0x7100001fU || (ins & 0xfffffc1fU) == 0x7200001fU) &&
            rFlagReady && ((ins >> 5) & 0x1fU) == rFlagReg && (i + 1) < maxReadInsns) {
            uint32_t nxt = insns[i + 1];
            if ((nxt & 0xff00001eU) == 0x54000000U) { // b.eq (0) or b.ne (1)
                BOOL isNE = (nxt & 1U) != 0;
                int32_t imm19 = (int32_t)((nxt >> 5) & 0x7ffffU);
                if (imm19 & 0x40000) imm19 -= 0x80000;
                int tgt = (i + 1) + imm19;
                BOOL taken = isNE ? (rFlagVal != 0) : (rFlagVal == 0);
                rFlagReady = NO;
                if (taken) {
                    if (imm19 <= 0 || tgt >= maxReadInsns) FF_FAIL_VEC4(i, ins);
                    i = tgt - 1;
                } else {
                    i += 1;
                }
                continue;
            }
        }

        // Helper compute base source for SIMD loads (rn != 31 handled after SP block above)
        #define FF_BASE_KIND(reg) \
            (((reg) < 31) ? ((rKind[reg] == R_THIS) ? S_THIS : ((rKind[reg] == R_SUBPTR) ? S_SUBPTR : ((rKind[reg] == R_SF) ? S_STATIC : S_NONE))) : S_NONE)

        // ldr qT, [xN, #uimm*16]
        if ((ins & 0xffc00000U) == 0x3dc00000U) {
            uint32_t rt = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int32_t off = (int32_t)(((ins >> 10) & 0xfffU) * 16U);
            uint8_t k = FF_BASE_KIND(rn);
            if (!k) FF_FAIL_VEC4(i, ins);
            for (int l = 0; l < 4; ++l) {
                sKind[rt][l] = k; sPtrOff[rt][l] = rPtrOff[rn]; sTI[rt][l] = rTI[rn]; sOff[rt][l] = rOff[rn] + off + l * 4;
            }
            continue;
        }

        // ldur qT, [xN, #simm9] (0x3cc00000U exact encoding for 128-bit Q unscaled load!)
        if ((ins & 0xffe00c00U) == 0x3cc00000U || (ins & 0xffe00c00U) == 0x3c400000U) {
            uint32_t rt = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int32_t simm9 = (int32_t)((ins >> 12) & 0x1ffU);
            if (simm9 & 0x100) simm9 -= 0x200;
            uint8_t k = FF_BASE_KIND(rn);
            if (!k) FF_FAIL_VEC4(i, ins);
            for (int l = 0; l < 4; ++l) {
                sKind[rt][l] = k; sPtrOff[rt][l] = rPtrOff[rn]; sTI[rt][l] = rTI[rn]; sOff[rt][l] = rOff[rn] + simm9 + l * 4;
            }
            continue;
        }

        // ldr dT, [xN, #uimm*8]
        if ((ins & 0xffc00000U) == 0xfd400000U) {
            uint32_t rt = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int32_t off = (int32_t)(((ins >> 10) & 0xfffU) * 8U);
            uint8_t k = FF_BASE_KIND(rn);
            if (!k) FF_FAIL_VEC4(i, ins);
            for (int l = 0; l < 2; ++l) {
                sKind[rt][l] = k; sPtrOff[rt][l] = rPtrOff[rn]; sTI[rt][l] = rTI[rn]; sOff[rt][l] = rOff[rn] + off + l * 4;
            }
            sKind[rt][2] = sKind[rt][3] = S_NONE;
            continue;
        }

        // ldur dT, [xN, #simm9]
        if ((ins & 0xffe00c00U) == 0xfc400000U) {
            uint32_t rt = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int32_t simm9 = (int32_t)((ins >> 12) & 0x1ffU);
            if (simm9 & 0x100) simm9 -= 0x200;
            uint8_t k = FF_BASE_KIND(rn);
            if (!k) FF_FAIL_VEC4(i, ins);
            for (int l = 0; l < 2; ++l) {
                sKind[rt][l] = k; sPtrOff[rt][l] = rPtrOff[rn]; sTI[rt][l] = rTI[rn]; sOff[rt][l] = rOff[rn] + simm9 + l * 4;
            }
            sKind[rt][2] = sKind[rt][3] = S_NONE;
            continue;
        }

        // ldp dT1, dT2, [xN, #simm7*8]
        if ((ins & 0xffc00000U) == 0x6d400000U) {
            uint32_t rt1 = ins & 0x1fU, rn = (ins >> 5) & 0x1fU, rt2 = (ins >> 10) & 0x1fU;
            int32_t simm7 = (int32_t)((ins >> 15) & 0x7fU);
            if (simm7 & 0x40) simm7 -= 0x80;
            int32_t off = simm7 * 8;
            uint8_t k = FF_BASE_KIND(rn);
            if (!k) FF_FAIL_VEC4(i, ins);
            for (int l = 0; l < 2; ++l) {
                sKind[rt1][l] = k; sPtrOff[rt1][l] = rPtrOff[rn]; sTI[rt1][l] = rTI[rn]; sOff[rt1][l] = rOff[rn] + off + l * 4;
                sKind[rt2][l] = k; sPtrOff[rt2][l] = rPtrOff[rn]; sTI[rt2][l] = rTI[rn]; sOff[rt2][l] = rOff[rn] + off + 8 + l * 4;
            }
            sKind[rt1][2] = sKind[rt1][3] = S_NONE;
            sKind[rt2][2] = sKind[rt2][3] = S_NONE;
            continue;
        }

        // ldp wT1, wT2, [xN, #simm7*4]
        if ((ins & 0xffc00000U) == 0x29400000U) {
            uint32_t rt1 = ins & 0x1fU, rn = (ins >> 5) & 0x1fU, rt2 = (ins >> 10) & 0x1fU;
            int32_t simm7 = (int32_t)((ins >> 15) & 0x7fU);
            if (simm7 & 0x40) simm7 -= 0x80;
            int32_t off = simm7 * 4;
            if (rn < 31 && (rKind[rn] == R_THIS || rKind[rn] == R_SUBPTR || rKind[rn] == R_SF)) {
                uint8_t k = (rKind[rn] == R_THIS) ? S_THIS : ((rKind[rn] == R_SUBPTR) ? S_SUBPTR : S_STATIC);
                if (rt1 < 31) {
                    rKind[rt1] = R_NONE; wHiKind[rt1] = S_NONE;
                    wKind[rt1] = k; wPtrOff[rt1] = rPtrOff[rn]; wTI[rt1] = rTI[rn]; wOff[rt1] = rOff[rn] + off;
                }
                if (rt2 < 31) {
                    rKind[rt2] = R_NONE; wHiKind[rt2] = S_NONE;
                    wKind[rt2] = k; wPtrOff[rt2] = rPtrOff[rn]; wTI[rt2] = rTI[rn]; wOff[rt2] = rOff[rn] + off + 4;
                }
                continue;
            }
            FF_FAIL_VEC4(i, ins);
        }

        // ldp sT1, sT2, [xN, #simm7*4]
        if ((ins & 0xffc00000U) == 0x2d400000U) {
            uint32_t rt1 = ins & 0x1fU, rn = (ins >> 5) & 0x1fU, rt2 = (ins >> 10) & 0x1fU;
            int32_t simm7 = (int32_t)((ins >> 15) & 0x7fU);
            if (simm7 & 0x40) simm7 -= 0x80;
            int32_t off = simm7 * 4;
            uint8_t k = FF_BASE_KIND(rn);
            if (!k) FF_FAIL_VEC4(i, ins);
            sKind[rt1][0] = k; sPtrOff[rt1][0] = rPtrOff[rn]; sTI[rt1][0] = rTI[rn]; sOff[rt1][0] = rOff[rn] + off;
            sKind[rt2][0] = k; sPtrOff[rt2][0] = rPtrOff[rn]; sTI[rt2][0] = rTI[rn]; sOff[rt2][0] = rOff[rn] + off + 4;
            for (int l = 1; l < 4; ++l) { sKind[rt1][l] = S_NONE; sKind[rt2][l] = S_NONE; }
            continue;
        }

        // ldr sT, [xN, #uimm12*4]
        if ((ins & 0xffc00000U) == 0xbd400000U) {
            uint32_t rt = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int32_t off = (int32_t)(((ins >> 10) & 0xfffU) * 4U);
            uint8_t k = FF_BASE_KIND(rn);
            if (!k) FF_FAIL_VEC4(i, ins);
            sKind[rt][0] = k; sPtrOff[rt][0] = rPtrOff[rn]; sTI[rt][0] = rTI[rn]; sOff[rt][0] = rOff[rn] + off;
            sKind[rt][1] = sKind[rt][2] = sKind[rt][3] = S_NONE;
            continue;
        }

        // ldur sT, [xN, #simm9]
        if ((ins & 0xffe00c00U) == 0xbc400000U) {
            uint32_t rt = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int32_t simm9 = (int32_t)((ins >> 12) & 0x1ffU);
            if (simm9 & 0x100) simm9 -= 0x200;
            uint8_t k = FF_BASE_KIND(rn);
            if (!k) FF_FAIL_VEC4(i, ins);
            sKind[rt][0] = k; sPtrOff[rt][0] = rPtrOff[rn]; sTI[rt][0] = rTI[rn]; sOff[rt][0] = rOff[rn] + simm9;
            sKind[rt][1] = sKind[rt][2] = sKind[rt][3] = S_NONE;
            continue;
        }
        #undef FF_BASE_KIND

        // fmov sD, sS
        if ((ins & 0xfffffc00U) == 0x1e204000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            sKind[rd][0] = sKind[rn][0]; sPtrOff[rd][0] = sPtrOff[rn][0]; sTI[rd][0] = sTI[rn][0]; sOff[rd][0] = sOff[rn][0];
            sKind[rd][1] = sKind[rd][2] = sKind[rd][3] = S_NONE;
            continue;
        }

        // fmov dD, dS
        if ((ins & 0xfffffc00U) == 0x1e604000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            for (int l = 0; l < 2; ++l) {
                sKind[rd][l] = sKind[rn][l]; sPtrOff[rd][l] = sPtrOff[rn][l]; sTI[rd][l] = sTI[rn][l]; sOff[rd][l] = sOff[rn][l];
            }
            sKind[rd][2] = sKind[rd][3] = S_NONE;
            continue;
        }

        // fmov sD, wS
        if ((ins & 0xfffffc00U) == 0x1e270000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            sKind[rd][0] = (rn < 31) ? wKind[rn] : S_NONE;
            sPtrOff[rd][0] = wPtrOff[rn]; sTI[rd][0] = wTI[rn]; sOff[rd][0] = wOff[rn];
            sKind[rd][1] = sKind[rd][2] = sKind[rd][3] = S_NONE;
            continue;
        }

        // fmov dD, xS (loads 2 packed floats from xS)
        if ((ins & 0xfffffc00U) == 0x9e670000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            sKind[rd][0] = (rn < 31) ? wKind[rn] : S_NONE;
            sPtrOff[rd][0] = wPtrOff[rn]; sTI[rd][0] = wTI[rn]; sOff[rd][0] = wOff[rn];
            sKind[rd][1] = (rn < 31) ? wHiKind[rn] : S_NONE;
            sPtrOff[rd][1] = wHiPtrOff[rn]; sTI[rd][1] = wHiTI[rn]; sOff[rd][1] = wHiOff[rn];
            sKind[rd][2] = sKind[rd][3] = S_NONE;
            continue;
        }

        // ins vD.s[idx], wS or ins vD.d[idx], xS
        if ((ins & 0xffe0fc00U) == 0x4e001c00U) {
            uint32_t imm5 = (ins >> 16) & 0x1fU;
            if ((imm5 & 7U) == 4U) {
                uint32_t idx = (imm5 >> 3) & 3U;
                uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
                sKind[rd][idx] = (rn < 31) ? wKind[rn] : S_NONE;
                sPtrOff[rd][idx] = wPtrOff[rn]; sTI[rd][idx] = wTI[rn]; sOff[rd][idx] = wOff[rn];
                continue;
            }
            if ((imm5 & 0xfU) == 8U) {
                uint32_t dIdx = (imm5 >> 4) & 1U;
                uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
                sKind[rd][dIdx * 2] = (rn < 31) ? wKind[rn] : S_NONE;
                sPtrOff[rd][dIdx * 2] = wPtrOff[rn]; sTI[rd][dIdx * 2] = wTI[rn]; sOff[rd][dIdx * 2] = wOff[rn];
                sKind[rd][dIdx * 2 + 1] = (rn < 31) ? wHiKind[rn] : S_NONE;
                sPtrOff[rd][dIdx * 2 + 1] = wHiPtrOff[rn]; sTI[rd][dIdx * 2 + 1] = wHiTI[rn]; sOff[rd][dIdx * 2 + 1] = wHiOff[rn];
                continue;
            }
        }

        // ins vD.s[dstIdx], vM.s[srcIdx] or ins vD.d[dstIdx], vM.d[srcIdx]
        if ((ins & 0xffe08400U) == 0x6e000400U) {
            uint32_t imm5 = (ins >> 16) & 0x1fU;
            uint32_t imm4 = (ins >> 11) & 0xfU;
            if ((imm5 & 7U) == 4U && (imm4 & 3U) == 0U) {
                uint32_t dIdx = (imm5 >> 3) & 3U;
                uint32_t sIdx = (imm4 >> 2) & 3U;
                uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
                sKind[rd][dIdx] = sKind[rn][sIdx]; sPtrOff[rd][dIdx] = sPtrOff[rn][sIdx];
                sTI[rd][dIdx] = sTI[rn][sIdx]; sOff[rd][dIdx] = sOff[rn][sIdx];
                continue;
            }
            if ((imm5 & 0xfU) == 8U && (imm4 & 7U) == 0U) {
                uint32_t dIdx = (imm5 >> 4) & 1U;
                uint32_t sIdx = (imm4 >> 3) & 1U;
                uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
                for (uint32_t l = 0; l < 2; ++l) {
                    sKind[rd][dIdx * 2 + l] = sKind[rn][sIdx * 2 + l];
                    sPtrOff[rd][dIdx * 2 + l] = sPtrOff[rn][sIdx * 2 + l];
                    sTI[rd][dIdx * 2 + l] = sTI[rn][sIdx * 2 + l];
                    sOff[rd][dIdx * 2 + l] = sOff[rn][sIdx * 2 + l];
                }
                continue;
            }
        }

        // mov sD, vN.s[idx] (dup scalar element)
        if ((ins & 0xffe0fc00U) == 0x5e000400U) {
            uint32_t imm5 = (ins >> 16) & 0x1fU;
            if ((imm5 & 7U) == 4U) {
                uint32_t idx = (imm5 >> 3) & 3U;
                uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
                sKind[rd][0] = sKind[rn][idx]; sPtrOff[rd][0] = sPtrOff[rn][idx];
                sTI[rd][0] = sTI[rn][idx]; sOff[rd][0] = sOff[rn][idx];
                sKind[rd][1] = sKind[rd][2] = sKind[rd][3] = S_NONE;
                continue;
            }
        }

        // mov vD.16b, vN.16b (orr vD, vN, vN)
        if ((ins & 0xbfe0fc00U) == 0x0ea01c00U && (((ins >> 16) & 0x1fU) == ((ins >> 5) & 0x1fU))) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int maxL = ((ins >> 30) & 1U) ? 4 : 2;
            for (int l = 0; l < 4; ++l) {
                if (l < maxL) {
                    sKind[rd][l] = sKind[rn][l]; sPtrOff[rd][l] = sPtrOff[rn][l];
                    sTI[rd][l] = sTI[rn][l]; sOff[rd][l] = sOff[rn][l];
                } else {
                    sKind[rd][l] = S_NONE;
                }
            }
            continue;
        }

        // ext.16b vD, vN, vM, #imm4 (32-bit aligned element shifts)
        if ((ins & 0xffe08400U) == 0x6e000000U) {
            uint32_t imm4 = (ins >> 11) & 0xfU;
            if ((imm4 & 3U) == 0U) {
                uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU, rm = (ins >> 16) & 0x1fU;
                uint32_t shiftLanes = imm4 >> 2;
                uint8_t nK[4]; int32_t nO[4]; uint32_t nP[4]; uint64_t nT[4];
                for (uint32_t l = 0; l < 4; ++l) {
                    uint32_t srcIdx = shiftLanes + l;
                    uint32_t srcReg = (srcIdx < 4U) ? rn : rm;
                    uint32_t srcLane = srcIdx & 3U;
                    nK[l] = sKind[srcReg][srcLane];
                    nO[l] = sOff[srcReg][srcLane];
                    nP[l] = sPtrOff[srcReg][srcLane];
                    nT[l] = sTI[srcReg][srcLane];
                }
                for (int l = 0; l < 4; ++l) {
                    sKind[rd][l] = nK[l]; sOff[rd][l] = nO[l]; sPtrOff[rd][l] = nP[l]; sTI[rd][l] = nT[l];
                }
                continue;
            }
        }

        // Reject any memory stores outside SP/cold-init or unhandled opcodes
        FF_FAIL_VEC4(i, ins);
    }
    #undef FF_FAIL_VEC4
    return NO;
}

static BOOL FFTryDecodeVec4GetterGadget(uint64_t fnAddr,
                                        const FFMachORanges *mr,
                                        uint64_t isPatchedFn,
                                        FFVec4GadgetInfo *outInfo) {
    return FFTryDecodeVec4GetterGadgetEx(fnAddr, mr, isPatchedFn, 0, 0, NULL, NULL, outInfo);
}

static BOOL FFIsTypeRangePureScalarOrGap(const FFIL2CPPContext *ctx,
                                        const uint32_t *tids,
                                        int tidCount,
                                        uint32_t rangeStart,
                                        uint32_t rangeSize,
                                        uint32_t maxSafeEnd,
                                        const FFGameOffsets *off,
                                        int *outScore) {
    if (!ctx || !tids || rangeStart < 0x338U || rangeStart + rangeSize > maxSafeEnd) return NO;
    if (rangeStart < 0x5a8U && (rangeStart + rangeSize) > 0x568U) return NO;
    if ((off->weaponCurAmmoOffset && !(rangeStart + rangeSize <= off->weaponCurAmmoOffset || rangeStart >= off->weaponCurAmmoOffset + 4U)) ||
        (off->weaponIsSightingOffset && !(rangeStart + rangeSize <= off->weaponIsSightingOffset || rangeStart >= off->weaponIsSightingOffset + 4U)) ||
        (off->weaponTssFireIntervalOffset && !(rangeStart + rangeSize <= off->weaponTssFireIntervalOffset || rangeStart >= off->weaponTssFireIntervalOffset + 8U)) ||
        (off->weaponTssScatterOffset && !(rangeStart + rangeSize <= off->weaponTssScatterOffset || rangeStart >= off->weaponTssScatterOffset + 8U)) ||
        (off->weaponGunFeelOffset && !(rangeStart + rangeSize <= off->weaponGunFeelOffset || rangeStart >= off->weaponGunFeelOffset + 8U)) ||
        (off->weaponSubStatOffset && !(rangeStart + rangeSize <= off->weaponSubStatOffset || rangeStart >= off->weaponSubStatOffset + 8U)) ||
        (off->weaponHitInfoOffset && !(rangeStart + rangeSize <= off->weaponHitInfoOffset || rangeStart >= off->weaponHitInfoOffset + 8U)) ||
        (off->bmpiUseLastAimOffset && !(rangeStart + rangeSize <= off->bmpiUseLastAimOffset || rangeStart >= off->bmpiUseLastAimOffset + 4U))) {
        return NO;
    }
    for (uint32_t i = 0; i < off->weaponFireIntervalCount && i < FF_MAX_TUNING_OFFSETS; ++i) {
        uint32_t f = off->weaponFireIntervalOffsets[i];
        if (f && !(rangeStart + rangeSize <= f || rangeStart >= f + 4U)) return NO;
    }
    for (uint32_t i = 0; i < off->weaponScatterCount && i < FF_MAX_TUNING_OFFSETS; ++i) {
        uint32_t f = off->weaponScatterOffsets[i];
        if (f && !(rangeStart + rangeSize <= f || rangeStart >= f + 4U)) return NO;
    }

    int score = 10;
    int overlapCount = 0;
    uint32_t rangeEnd = rangeStart + rangeSize;
    int verifiedTypes = 0;
    for (int ti = 0; ti < tidCount; ++ti) {
        uint32_t curTid = tids[ti];
        if (curTid == UINT32_MAX || curTid >= ctx->tdCount) continue;
        for (int hop = 0; hop < 4 && curTid != UINT32_MAX && curTid < ctx->tdCount; ++hop) {
            uint32_t u[24] = {0};
            if (!FFReadTypeDef(ctx, curTid, u)) return NO;
            verifiedTypes++;
            uint32_t fStart = u[8], fCnt = u[17] & 0xffffU;
            uint64_t foArr = 0;
            if (fStart != 0xffffffffU && fCnt > 0) {
                if (!FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)curTid * 8ULL, &foArr) || !foArr) {
                    return NO;
                }
                for (uint32_t k = 0; k < fCnt; ++k) {
                    uint32_t f[3] = {0};
                    if (!FFReadFieldDef(ctx, fStart + k, f)) return NO;
                    uint32_t foff = 0;
                    if (!FFProcReadU32Retry(foArr + (uint64_t)k * 4ULL, &foff)) return NO;
                    if (foff < 0x10U) continue;
                    uint32_t tt = 0, subTid = UINT32_MAX;
                    if (!FFReadIl2CppTypeInfo(ctx, f[1], &tt, &subTid)) return NO;
                    uint32_t fsz = 8;
                    if (tt == 2 || tt == 4 || tt == 5) fsz = 1;
                    else if (tt == 6 || tt == 7) fsz = 2;
                    else if (tt == 8 || tt == 9 || tt == 12) fsz = 4;
                    else if (tt == 17) fsz = 16;
                    if (foff < rangeEnd && (foff + fsz) > rangeStart) {
                        overlapCount++;
                        if (tt == 2 || tt == 8 || tt == 9 || tt == 12) {
                            if (tt == 9) score += 2;
                        } else if (tt == 17 && subTid != UINT32_MAX) {
                            char sn[64] = {0};
                            uint32_t su[24] = {0};
                            if (FFReadTypeDef(ctx, subTid, su) &&
                                strcmp(FFMetaCStr(ctx, su[0], sn, sizeof(sn)), "ResourceID") == 0) {
                                if ((foff + 4U) > rangeStart) score += 1;
                            } else {
                                return NO;
                            }
                        } else {
                            return NO;
                        }
                    }
                }
            }
            uint32_t parentIdx = u[4];
            if (parentIdx == 0xffffffffU) break;
            curTid = FFResolveTypeDefIndexFromIl2CppType(ctx, parentIdx);
        }
    }
    if (verifiedTypes == 0) return NO;
    if (overlapCount == 0) score += 100;
    else if (rangeStart >= 0x4d0U && rangeEnd <= 0x4e8U) score += 40;
    else if (rangeStart >= 0x38cU && rangeEnd <= 0x39cU) score += 35;
    else if (rangeStart >= 0x338U && rangeEnd <= 0x348U) score += 30;
    if (outScore) *outScore = score;
    return YES;
}

/// Inspects `IFix.WrappersManagerImpl.IsPatched(int id)` in live RAM:
/// returns `1` = verified unpatched, `0` = unknown layout, `-1` = patched.
static int FFCheckIFixMethodUnpatched(uint64_t isPatchedFn,
                                      const FFMachORanges *mr,
                                      uint32_t ifixId,
                                      BOOL hasIfixId,
                                      void (^logger)(NSString *)) {
    if (!isPatchedFn || !mr) return 0;

    static uint64_t sParsedFn = 0;
    static int sParseMode = 0; // 0=unknown, 1=alwaysZero, 2=cctorZero, 3=arrayNull, 4=arrayCheck
    static uint64_t sArrPtr = 0;
    static uint32_t sArrLen = 0;
    static uint32_t sElemKind = 0; // 1=byte, 4=u32, 8=u64, 9=bitset
    static BOOL sLoggedOnce = NO;

    if (sParsedFn != isPatchedFn) {
        sParsedFn = isPatchedFn;
        sParseMode = 0;
        sArrPtr = 0;
        sArrLen = 0;
        sElemKind = 0;
        sLoggedOnce = NO;

        uint32_t ins[48] = {0};
        if (FFProcMemReadRetry(isPatchedFn, ins, 32 * sizeof(uint32_t))) {
            int nIns = FFProcMemReadRetry(isPatchedFn + 32 * sizeof(uint32_t), ins + 32, 16 * sizeof(uint32_t)) ? 48 : 32;
            // Trivial `mov w0, #0; ret`
            if ((ins[0] == 0x52800000U || ins[0] == 0x2a1f03e0U) && ins[1] == 0xd65f03c0U) {
                sParseMode = 1;
            } else {
                uint64_t lowerData = (mr->dataStart && mr->dataConstStart)
                    ? MIN(mr->dataStart, mr->dataConstStart)
                    : (mr->dataStart ? mr->dataStart : mr->dataConstStart);
                uint64_t upperData = MAX(mr->dataEnd, mr->dataConstEnd);

                enum { IK_NONE = 0, IK_ADDR, IK_CLS, IK_SF, IK_OBJ };
                uint8_t k[32] = {0};
                uint64_t val[32] = {0};
                uint64_t tiSlotFound = 0, clsFound = 0, sfFound = 0, ptrFound = 0;
                uint32_t detectedElem = 0;
                BOOL sawShift3 = NO;

                for (int i = 0; i < nIns; ++i) {
                    uint32_t w = ins[i];
                    uint64_t pc = isPatchedFn + (uint64_t)i * 4ULL;
                    if (w == 0xd65f03c0U) break;
                    if ((w & 0x9f000000U) == 0x90000000U || (w & 0x9f000000U) == 0x10000000U) {
                        uint32_t rd = w & 0x1fU;
                        int64_t imm = (int64_t)(((uint64_t)((w >> 5) & 0x7ffffU) << 2) | ((w >> 29) & 0x3U));
                        if (imm & (1LL << 20)) imm -= (1LL << 21);
                        if (rd < 31U) {
                            k[rd] = IK_ADDR;
                            val[rd] = ((w & 0x80000000U) != 0)
                                ? ((pc & ~0xfffULL) + (uint64_t)(imm << 12))
                                : (uint64_t)((int64_t)pc + imm);
                        }
                    } else if ((w & 0xff800000U) == 0x91000000U) {
                        uint32_t rd = w & 0x1fU, rn = (w >> 5) & 0x1fU;
                        uint32_t imm12 = (w >> 10) & 0xfffU;
                        if ((w & (1U << 22)) != 0) imm12 <<= 12;
                        if (rd < 31U && rn < 31U && k[rn] == IK_ADDR) {
                            k[rd] = IK_ADDR; val[rd] = val[rn] + imm12;
                        }
                    } else if ((w & 0xffc00000U) == 0xf9400000U) {
                        uint32_t rd = w & 0x1fU, rn = (w >> 5) & 0x1fU;
                        uint32_t imm = ((w >> 10) & 0xfffU) * 8U;
                        if (rd < 31U && rn < 31U) {
                            if (k[rn] == IK_ADDR) {
                                uint64_t slot = val[rn] + imm;
                                uint64_t cp = 0;
                                if (slot >= lowerData && slot < upperData && FFProcReadU64Retry(slot, &cp)) {
                                    cp &= 0x0000ffffffffffffULL;
                                    if (cp >= 0x100000000ULL && cp < 0x0000800000000000ULL) {
                                        tiSlotFound = slot;
                                        clsFound = cp;
                                        k[rd] = IK_CLS; val[rd] = cp;
                                    } else {
                                        k[rd] = IK_NONE;
                                    }
                                }
                            } else if (k[rn] == IK_CLS && imm == 0xb8U) {
                                uint64_t sf = 0;
                                if (FFProcReadU64Retry(val[rn] + 0xb8U, &sf)) {
                                    sf &= 0x0000ffffffffffffULL;
                                    sfFound = sf;
                                    if (sf >= 0x100000000ULL && sf < 0x0000800000000000ULL) {
                                        k[rd] = IK_SF; val[rd] = sf;
                                    } else {
                                        k[rd] = IK_NONE;
                                    }
                                }
                            } else if (k[rn] == IK_SF || k[rn] == IK_OBJ) {
                                uint64_t obj = 0;
                                if (FFProcReadU64Retry(val[rn] + imm, &obj)) {
                                    obj &= 0x0000ffffffffffffULL;
                                    ptrFound = obj;
                                    if (obj >= 0x100000000ULL && obj < 0x0000800000000000ULL) {
                                        k[rd] = IK_OBJ; val[rd] = obj;
                                    } else {
                                        k[rd] = IK_NONE;
                                    }
                                }
                            } else {
                                k[rd] = IK_NONE;
                            }
                        }
                    } else if ((w & 0xffe00c00U) == 0xf8600800U) { // ldr xD, [xN, wM/xM, ext/lsl #3]
                        detectedElem = 8U;
                    } else if ((w & 0xffe00c00U) == 0xb8600800U) { // ldr wD, [xN, wM/xM, ext/lsl #2]
                        detectedElem = 4U;
                    } else if ((w & 0xffe00c00U) == 0x38600800U) { // ldrb wD, [xN, wM/xM]
                        detectedElem = sawShift3 ? 9U : 1U;
                    } else if ((w & 0xffe00000U) == 0x8b200000U || (w & 0xff200000U) == 0x8b000000U) {
                        // add xD, xN, wM/xM, {uxtw,sxtw,lsl} #shift followed by ldr/ldrb [xD, #0x20]
                        uint32_t sh = ((w & 0xffe00000U) == 0x8b200000U) ? ((w >> 10) & 7U) : ((w >> 10) & 0x3fU);
                        if (sh == 3U) detectedElem = 8U;
                        else if (sh == 2U) detectedElem = 4U;
                        else if (sh == 0U && detectedElem == 0U) detectedElem = sawShift3 ? 9U : 1U;
                    } else if ((w & 0x7ffffc00U) == 0x53037c00U || (w & 0x7ffffc00U) == 0x13037c00U) { // lsr/asr #3
                        sawShift3 = YES;
                    }
                }

                if (clsFound) {
                    uint32_t cctor = 0;
                    if (FFProcReadU32Retry(clsFound + 0xe0U, &cctor) && cctor == 0U) {
                        sParseMode = 2;
                    } else if (sfFound == 0ULL || ptrFound == 0ULL) {
                        sParseMode = 3;
                    } else if (ptrFound >= 0x100000000ULL && ptrFound < 0x0000800000000000ULL) {
                        uint32_t len = 0;
                        if (FFProcReadU32Retry(ptrFound + 0x18U, &len) && len <= 500000U && detectedElem != 0U) {
                            sParseMode = 4;
                            sArrPtr = ptrFound;
                            sArrLen = len;
                            sElemKind = detectedElem;
                        }
                    }
                }
                if (!sLoggedOnce) {
                    sLoggedOnce = YES;
                    FFLog(logger, @"[IFixProbe] fn=%#llx mode=%d ti=%#llx sf=%#llx arr=%#llx len=%u elem=%u",
                          isPatchedFn, sParseMode, tiSlotFound ? (tiSlotFound - mr->ufBase) : 0ULL,
                          sfFound, ptrFound, sArrLen, sElemKind);
                }
            }
        }
    }

    if (sParseMode == 1 || sParseMode == 2 || sParseMode == 3) return 1;
    if (sParseMode == 4 && hasIfixId) {
        if (sElemKind == 9U) {
            uint32_t byteIdx = ifixId >> 3;
            if (byteIdx >= sArrLen) return 1;
            uint8_t b = 0;
            if (!FFProcMemRead(sArrPtr + 0x20ULL + byteIdx, &b, 1)) return 0;
            return ((b & (1U << (ifixId & 7U))) == 0U) ? 1 : -1;
        }
        if (ifixId >= sArrLen) return 1;
        if (sElemKind == 1U) {
            uint8_t b = 0;
            if (!FFProcMemRead(sArrPtr + 0x20ULL + ifixId, &b, 1)) return 0;
            return (b == 0U) ? 1 : -1;
        }
        if (sElemKind == 4U) {
            uint32_t v = 0;
            if (!FFProcMemRead(sArrPtr + 0x20ULL + (uint64_t)ifixId * 4ULL, &v, 4)) return 0;
            return (v == 0U) ? 1 : -1;
        }
        if (sElemKind == 8U) {
            uint64_t v = 0;
            if (!FFProcMemRead(sArrPtr + 0x20ULL + (uint64_t)ifixId * 8ULL, &v, 8)) return 0;
            return (v == 0ULL) ? 1 : -1;
        }
    }
    return 0;
}

static uint64_t FFInferIsPatchedFnFromCodePtr(uint64_t fnAddr, const FFMachORanges *mr) {
    if (!mr || fnAddr < mr->textStart || fnAddr + 24 * 4ULL > mr->textEnd) return 0;
    uint32_t insns[24] = {0};
    if (!FFProcMemRead(fnAddr, insns, sizeof(insns))) return 0;
    BOOL sawW0 = NO;
    BOOL sawX1Zero = NO;
    for (int i = 0; i < 20; ++i) {
        uint32_t ins = insns[i];
        // movz w0/wD, #imm or movk w0, #imm or add w0, wD, #imm
        if (((ins & 0x7f800000U) == 0x52800000U || (ins & 0x7f800000U) == 0x72800000U) &&
            (ins & 0x1fU) == 0U) {
            sawW0 = YES;
            continue;
        }
        // mov x1, #0 / mov w1, #0 / mov x1, xzr
        if (ins == 0xd2800001U || ins == 0x52800001U || ins == 0xaa1f03e1U || ins == 0x2a1f03e1U) {
            sawX1Zero = YES;
            continue;
        }
        // bl tgt followed by cbz w0 or tbz w0, #0
        if ((ins & 0xfc000000U) == 0x94000000U && sawW0 && sawX1Zero && i + 1 < 22) {
            uint32_t nextIns = insns[i + 1];
            BOOL isGuard = ((nextIns & 0xff00001fU) == 0x34000000U ||
                            (nextIns & 0xfff8001fU) == 0x36000000U);
            if (isGuard) {
                int32_t imm26 = (int32_t)(ins & 0x03ffffffU);
                if (imm26 & 0x02000000) imm26 -= 0x04000000;
                uint64_t tgt = (uint64_t)((int64_t)(fnAddr + (uint64_t)i * 4ULL) + (int64_t)imm26 * 4LL);
                if (tgt >= mr->textStart && tgt < mr->textEnd) return tgt;
            }
            sawW0 = NO;
            sawX1Zero = NO;
        }
    }
    return 0;
}

static uint64_t FFInferIsPatchedFnFallback(const FFMachORanges *mr,
                                           const FFGameOffsets *off,
                                           const uint64_t *modMethodPtrs,
                                           const uint32_t *modMethodCounts,
                                           const BOOL *modIsCore,
                                           int modCnt) {
    if (!mr) return 0;
    if (off) {
        uint64_t known[12] = {
            off->weaponOrigAimFn, off->weaponLgbkFn, off->weaponOrigScatterFn,
            off->weaponOrigScatterKglFn, off->weaponOrigScatterLoejFn,
            off->fnWpnFireInterval1, off->fnWpnFireInterval2, off->fnWpnScatter,
            off->fnAttrFireInterval1, off->fnAttrGetReloadScale,
            off->fnAttrAddReloadScale, off->fnPlayerReloadWeapon
        };
        for (int i = 0; i < 12; ++i) {
            if (!known[i]) continue;
            uint64_t p = FFInferIsPatchedFnFromCodePtr(known[i], mr);
            if (p) return p;
        }
    }
    if (!modMethodPtrs || !modMethodCounts || !modIsCore || modCnt <= 0) return 0;
    for (int mi = 0; mi < modCnt; ++mi) {
        if (modIsCore[mi] || !modMethodPtrs[mi] || modMethodCounts[mi] == 0) continue;
        uint32_t limit = (modMethodCounts[mi] < 128U) ? modMethodCounts[mi] : 128U;
        uint64_t ptrs[128] = {0};
        if (!FFProcMemRead(modMethodPtrs[mi], ptrs, (size_t)limit * sizeof(uint64_t))) continue;
        for (uint32_t k = 0; k < limit; ++k) {
            uint64_t fn = ptrs[k] & 0x0000ffffffffffffULL;
            if (fn > 0 && fn < 0x10000000ULL) fn += mr->ufBase;
            uint64_t p = FFInferIsPatchedFnFromCodePtr(fn, mr);
            if (p) return p;
        }
    }
    return 0;
}

static BOOL FFTryDecodeSimpleStaticVec4Q(const uint32_t *insns,
                                        int maxInsns,
                                        uint64_t fnBase,
                                        const FFMachORanges *mr,
                                        FFVec4GadgetInfo *outInfo) {
    if (!insns || maxInsns < 2 || !mr || !outInfo) return NO;
    enum { K_NONE = 0, K_TI_ADDR, K_TI_CLS, K_SF };
    uint8_t kind[32] = {0};
    uint64_t addrVal[32] = {0};
    int32_t regOff[32] = {0};
    uint8_t flagReady[32] = {0};
    uint64_t flagAddrVal[32] = {0};
    uint8_t cctorReady[32] = {0};

    BOOL qValid[4] = {NO, NO, NO, NO};
    int32_t qBaseOff[4] = {0, 0, 0, 0};
    BOOL laneValid[4] = {NO, NO, NO, NO};
    int32_t laneOff[4] = {0, 0, 0, 0};
    uint64_t tiAddr = 0;

    int limit = (maxInsns > 48) ? 48 : maxInsns;
    for (int i = 0; i < limit; ++i) {
        uint32_t ins = insns[i];
        uint64_t pc = fnBase + (uint64_t)i * 4ULL;

        // pacibsp / nop / hint
        if (ins == 0xd503237fU || ins == 0xd503201fU) continue;
        // Frame prologue/epilogue: GPR & SIMD stp/ldp on SP, sub/add SP, add x29, sp, #imm
        if ((ins & 0x3a000000U) == 0x28000000U && ((ins >> 5) & 0x1fU) == 31U) continue;
        if ((ins & 0x7f800000U) == 0x51000000U && ((ins >> 5) & 0x1fU) == 31U && (ins & 0x1fU) == 31U) continue;
        if ((ins & 0xff800000U) == 0x91000000U && ((ins >> 5) & 0x1fU) == 31U &&
            ((ins & 0x1fU) == 31U || (ins & 0x1fU) == 29U)) continue;

        // ret
        if (ins == 0xd65f03c0U) {
            if (((tiAddr >= mr->dataStart && tiAddr < mr->dataEnd) ||
                 (tiAddr >= mr->dataConstStart && tiAddr < mr->dataConstEnd)) &&
                laneValid[0] && laneValid[1] && laneValid[2] && laneValid[3] &&
                laneOff[0] >= 0 &&
                laneOff[1] == laneOff[0] + 4 &&
                laneOff[2] == laneOff[0] + 8 &&
                laneOff[3] == laneOff[0] + 12) {
                memset(outInfo, 0, sizeof(*outInfo));
                outInfo->mode = 3;
                outInfo->vecOff = (uint32_t)laneOff[0];
                outInfo->staticTiRVA = (uint32_t)(tiAddr - mr->ufBase);
                outInfo->usedIFix = NO;
                return YES;
            }
            return NO;
        }

        // Unconditional forward branch within decoded prefix
        if ((ins & 0xfc000000U) == 0x14000000U) {
            int32_t imm26 = (int32_t)(ins & 0x03ffffffU);
            if (imm26 & 0x02000000) imm26 -= 0x04000000;
            int tgt = i + imm26;
            if (imm26 > 0 && tgt < limit) { i = tgt - 1; continue; }
            return NO;
        }

        // tbnz wD, #0, skip OR cbnz wD, skip (supports scheduled instructions between ldrb/ldr +0xe0 and branch)
        if ((ins & 0xfff80000U) == 0x37000000U || (ins & 0xff000000U) == 0x35000000U) {
            uint32_t rt = ins & 0x1fU;
            if (rt < 31U && (flagReady[rt] || cctorReady[rt])) {
                int32_t disp = ((ins & 0xff000000U) == 0x37000000U)
                    ? (int32_t)((ins >> 5) & 0x3fffU) : (int32_t)((ins >> 5) & 0x7ffffU);
                int32_t signBit = ((ins & 0xff000000U) == 0x37000000U) ? 0x2000 : 0x40000;
                if (disp & signBit) disp -= (signBit << 1);
                int tgt = i + disp;
                if (disp > 0 && tgt < limit) {
                    if (flagReady[rt]) {
                        uint8_t flagVal = 0;
                        BOOL liveInit = (FFProcMemRead(flagAddrVal[rt], &flagVal, 1) && (flagVal & 1U) != 0U);
                        if (!liveInit && !FFIsMethodInitStubSpan(insns, i + 1, tgt)) return NO;
                    }
                    i = tgt - 1;
                    continue;
                }
            }
            return NO;
        }

        // tbz wD, #0, cold_thunk OR cbz wD, cold_thunk for cctor != 0 check (not taken when cctor != 0)
        if ((ins & 0xfff80000U) == 0x36000000U || (ins & 0xff000000U) == 0x34000000U) {
            uint32_t rt = ins & 0x1fU;
            if (rt < 31U && cctorReady[rt]) {
                continue;
            }
            return NO;
        }

        // movz / movk / movn wD/xD
        if ((ins & 0x7f800000U) == 0x52800000U ||
            (ins & 0x7f800000U) == 0x72800000U ||
            (ins & 0x7f800000U) == 0x12800000U) {
            uint32_t rd = ins & 0x1fU;
            if (rd < 31U) {
                kind[rd] = K_NONE; addrVal[rd] = 0; regOff[rd] = 0;
                flagReady[rd] = 0; cctorReady[rd] = 0;
            }
            continue;
        }

        // mov xD, xN
        if ((ins & 0xffe0ffe0U) == 0xaa0003e0U) {
            uint32_t rd = ins & 0x1fU, rm = (ins >> 16) & 0x1fU;
            if (rd < 31U && rm < 31U) {
                kind[rd] = kind[rm]; addrVal[rd] = addrVal[rm]; regOff[rd] = regOff[rm];
                flagReady[rd] = flagReady[rm]; flagAddrVal[rd] = flagAddrVal[rm];
                cctorReady[rd] = cctorReady[rm];
            }
            continue;
        }

        // adr / adrp xD
        if ((ins & 0x9f000000U) == 0x10000000U || (ins & 0x9f000000U) == 0x90000000U) {
            uint32_t rd = ins & 0x1fU;
            if (rd < 31U) {
                int64_t imm = (int64_t)(((uint64_t)((ins >> 5) & 0x7ffffU) << 2) | ((ins >> 29) & 0x3U));
                if (imm & (1LL << 20)) imm -= (1LL << 21);
                kind[rd] = K_TI_ADDR;
                addrVal[rd] = ((ins & 0x80000000U) != 0)
                    ? ((pc & ~0xfffULL) + (uint64_t)(imm << 12))
                    : (uint64_t)((int64_t)pc + imm);
                regOff[rd] = 0;
                flagReady[rd] = 0;
                cctorReady[rd] = 0;
            }
            continue;
        }

        // add xD, xN, #imm12
        if ((ins & 0xff800000U) == 0x91000000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            uint32_t imm12 = (ins >> 10) & 0xfffU;
            if ((ins & (1U << 22)) != 0) imm12 <<= 12;
            if (rd < 31U && rn < 31U) {
                flagReady[rd] = 0; cctorReady[rd] = 0;
                if (kind[rn] == K_TI_ADDR) {
                    kind[rd] = K_TI_ADDR; addrVal[rd] = addrVal[rn] + imm12; regOff[rd] = 0;
                } else if (kind[rn] == K_SF || kind[rn] == K_TI_CLS) {
                    kind[rd] = kind[rn]; addrVal[rd] = addrVal[rn]; regOff[rd] = regOff[rn] + (int32_t)imm12;
                } else {
                    kind[rd] = K_NONE;
                }
            }
            continue;
        }

        // ldrb wD, [xN, #imm12] (s_Il2CppMethodInitialized check)
        if ((ins & 0xffc00000U) == 0x39400000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            uint32_t imm12 = (ins >> 10) & 0xfffU;
            if (rd < 31U && rn < 31U && kind[rn] == K_TI_ADDR) {
                flagReady[rd] = 1U;
                flagAddrVal[rd] = addrVal[rn] + imm12;
                kind[rd] = K_NONE;
                cctorReady[rd] = 0;
                continue;
            }
            return NO;
        }

        // ldr wD, [xN, #imm12*4] (cctor_finished at +0xe0)
        if ((ins & 0xffc00000U) == 0xb9400000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            uint32_t imm = ((ins >> 10) & 0xfffU) * 4U;
            if (rd < 31U && rn < 31U && kind[rn] == K_TI_CLS && regOff[rn] + (int32_t)imm == 0xe0) {
                cctorReady[rd] = 1U;
                flagReady[rd] = 0;
                kind[rd] = K_NONE;
                continue;
            }
            return NO;
        }

        // ldr xD, [xN, #imm12*8]
        if ((ins & 0xffc00000U) == 0xf9400000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            uint32_t imm = ((ins >> 10) & 0xfffU) * 8U;
            if (rd >= 31U || rn >= 31U) return NO;
            flagReady[rd] = 0; cctorReady[rd] = 0;
            if (kind[rn] == K_TI_ADDR) {
                uint64_t tiCand = addrVal[rn] + imm;
                if ((tiCand >= mr->dataStart && tiCand < mr->dataEnd) ||
                    (tiCand >= mr->dataConstStart && tiCand < mr->dataConstEnd)) {
                    tiAddr = tiCand;
                    kind[rd] = K_TI_CLS; addrVal[rd] = tiAddr; regOff[rd] = 0;
                    continue;
                }
            }
            if (kind[rn] == K_TI_CLS && regOff[rn] + (int32_t)imm == 0xb8) {
                kind[rd] = K_SF; addrVal[rd] = addrVal[rn]; regOff[rd] = 0;
                continue;
            }
            return NO;
        }

        // ldr qD, [xN, #imm12*16] or ldur qD, [xN, #simm9]
        if ((ins & 0xffc00000U) == 0x3dc00000U || (ins & 0xffe00c00U) == 0x3cc00000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            int32_t imm = 0;
            if ((ins & 0xffc00000U) == 0x3dc00000U) {
                imm = (int32_t)(((ins >> 10) & 0xfffU) * 16U);
            } else {
                int32_t s9 = (int32_t)((ins >> 12) & 0x1ffU);
                if (s9 & 0x100) s9 -= 0x200;
                imm = s9;
            }
            if (rn < 31U && kind[rn] == K_SF && rd < 4U) {
                int32_t base = regOff[rn] + imm;
                qValid[rd] = YES;
                qBaseOff[rd] = base;
                laneValid[rd] = YES;
                laneOff[rd] = base;
                continue;
            }
            return NO;
        }

        // ldp dA, dB, [xN, #simm7*8]
        if ((ins & 0xffc00000U) == 0x6d400000U) {
            uint32_t rt1 = ins & 0x1fU, rn = (ins >> 5) & 0x1fU, rt2 = (ins >> 10) & 0x1fU;
            int32_t s7 = (int32_t)((ins >> 15) & 0x7fU);
            if (s7 & 0x40) s7 -= 0x80;
            if (rn < 31U && kind[rn] == K_SF && rt1 < 4U && rt2 < 4U) {
                int32_t base = regOff[rn] + s7 * 8;
                qValid[rt1] = YES; qBaseOff[rt1] = base;
                laneValid[rt1] = YES; laneOff[rt1] = base;
                qValid[rt2] = YES; qBaseOff[rt2] = base + 8;
                laneValid[rt2] = YES; laneOff[rt2] = base + 8;
                continue;
            }
            return NO;
        }

        // ldp sA, sB, [xN, #simm7*4]
        if ((ins & 0xffc00000U) == 0x2d400000U) {
            uint32_t rt1 = ins & 0x1fU, rn = (ins >> 5) & 0x1fU, rt2 = (ins >> 10) & 0x1fU;
            int32_t s7 = (int32_t)((ins >> 15) & 0x7fU);
            if (s7 & 0x40) s7 -= 0x80;
            if (rn < 31U && kind[rn] == K_SF && rt1 < 4U && rt2 < 4U) {
                int32_t base = regOff[rn] + s7 * 4;
                laneValid[rt1] = YES; laneOff[rt1] = base;
                laneValid[rt2] = YES; laneOff[rt2] = base + 4;
                continue;
            }
            return NO;
        }

        // ldr sD, [xN, #imm12*4]
        if ((ins & 0xffc00000U) == 0xbd400000U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            uint32_t imm = ((ins >> 10) & 0xfffU) * 4U;
            if (rn < 31U && kind[rn] == K_SF && rd < 4U) {
                laneValid[rd] = YES; laneOff[rd] = regOff[rn] + (int32_t)imm;
                continue;
            }
            return NO;
        }

        // dup sD, vN.s[idx] (mov sD, vN.s[idx])
        if ((ins & 0xffe0fc00U) == 0x5e000400U) {
            uint32_t rd = ins & 0x1fU, rn = (ins >> 5) & 0x1fU;
            uint32_t imm5 = (ins >> 16) & 0x1fU;
            if ((imm5 & 0x7U) == 4U && rd < 4U && rn < 4U && qValid[rn]) {
                uint32_t idx = (imm5 >> 3) & 3U;
                laneValid[rd] = YES;
                laneOff[rd] = qBaseOff[rn] + (int32_t)(idx * 4U);
                continue;
            }
            return NO;
        }

        // fmov sD, sM
        if ((ins & 0xfffffc00U) == 0x1e204000U) {
            uint32_t rd = ins & 0x1fU, rm = (ins >> 5) & 0x1fU;
            if (rd < 4U && rm < 4U && laneValid[rm]) {
                laneValid[rd] = YES; laneOff[rd] = laneOff[rm];
                continue;
            }
            return NO;
        }

        return NO;
    }
    return NO;
}

static BOOL FFIsLiveStatic4FSafe(uint64_t ufBase,
                                 const FFVec4GadgetInfo *gi,
                                 BOOL allowIFix,
                                 BOOL *outTier1) {
    if (outTier1) *outTier1 = NO;
    if (!ufBase || !gi || gi->mode != 3 || gi->staticTiRVA == 0) return NO;
    if (gi->usedIFix && !allowIFix) return NO;
    uint64_t clsPtr = 0;
    if (!FFProcMemRead(ufBase + gi->staticTiRVA, &clsPtr, sizeof(clsPtr))) return NO;
    clsPtr &= 0x0000ffffffffffffULL;
    if (clsPtr < 0x100000000ULL || clsPtr >= 0x0000800000000000ULL) return NO;

    uint32_t cctor = 0;
    uint64_t sf = 0;
    if (!FFProcMemRead(clsPtr + 0xe0U, &cctor, sizeof(cctor)) || cctor == 0) return NO;
    if (!FFProcMemRead(clsPtr + 0xb8U, &sf, sizeof(sf))) return NO;
    sf &= 0x0000ffffffffffffULL;
    if (sf < 0x100000000ULL || sf >= 0x0000800000000000ULL) return NO;

    uint64_t strPtrs[2] = {0, 0};
    FFProcMemRead(clsPtr + 0x10U, strPtrs, sizeof(strPtrs));
    char clsName[64] = {0};
    char clsNs[64] = {0};
    uint64_t np = strPtrs[0] & 0x0000ffffffffffffULL;
    uint64_t sp = strPtrs[1] & 0x0000ffffffffffffULL;
    if (np >= 0x100000000ULL && np < 0x0000800000000000ULL) {
        FFProcMemRead(np, clsName, sizeof(clsName) - 1U);
    }
    if (sp >= 0x100000000ULL && sp < 0x0000800000000000ULL) {
        FFProcMemRead(sp, clsNs, sizeof(clsNs) - 1U);
    }
    if ((uint8_t)clsName[0] < 0x20U || (uint8_t)clsName[0] > 0x7eU) return NO;
    clsName[63] = '\0';
    clsNs[63] = '\0';

    static const char *const kBadNames[] = {
        "GameVarDef", "Bounds", "Matrix4x4", "Physics", "Physics2D",
        "Camera", "Time", "Input", "Screen", "RenderSettings",
        "QualitySettings", "AudioSettings", "Application", "Debug",
        "Shader", "Material", "Mathf", "Random", "Player", "Match"
    };
    for (size_t i = 0; i < sizeof(kBadNames) / sizeof(kBadNames[0]); ++i) {
        if (strcmp(clsName, kBadNames[i]) == 0) return NO;
    }

    uint64_t words[2] = {0, 0};
    if (!FFProcMemRead(sf + gi->vecOff, words, sizeof(words))) return NO;
    for (int wi = 0; wi < 2; ++wi) {
        uint64_t w = words[wi] & 0x0000ffffffffffffULL;
        if (w >= 0x100000000ULL && w < 0x0000800000000000ULL) {
            uint64_t kp = 0;
            if (FFProcMemRead(w, &kp, sizeof(kp))) {
                kp &= 0x0000ffffffffffffULL;
                if (kp >= 0x100000000ULL && kp < 0x0000800000000000ULL) return NO;
            }
        }
    }

    uint32_t u32[4];
    float f32[4];
    memcpy(u32, words, sizeof(u32));
    memcpy(f32, words, sizeof(f32));

    // Reject common immutable/sentinel constants (zero/clear, one/white, black, Quaternion.identity)
    BOOL allZero = (f32[0] == 0.0f && f32[1] == 0.0f && f32[2] == 0.0f && f32[3] == 0.0f);
    BOOL allOne = (f32[0] == 1.0f && f32[1] == 1.0f && f32[2] == 1.0f && f32[3] == 1.0f);
    BOOL isQuatIdent = (f32[0] == 0.0f && f32[1] == 0.0f && f32[2] == 0.0f && f32[3] == 1.0f);
    if (allZero || allOne || isQuatIdent) return NO;

    BOOL isUnityVec4Inf = (strcmp(clsNs, "UnityEngine") == 0 && strcmp(clsName, "Vector4") == 0 &&
                           ((u32[0] == 0x7f800000U && u32[1] == 0x7f800000U && u32[2] == 0x7f800000U && u32[3] == 0x7f800000U) ||
                            (u32[0] == 0xff800000U && u32[1] == 0xff800000U && u32[2] == 0xff800000U && u32[3] == 0xff800000U)));
    BOOL isUnityColorSafe = (strcmp(clsNs, "UnityEngine") == 0 && strcmp(clsName, "Color") == 0 &&
                             isfinite(f32[0]) && isfinite(f32[1]) && isfinite(f32[2]) && isfinite(f32[3]) &&
                             f32[0] >= 0.0f && f32[0] <= 1.0f && f32[1] >= 0.0f && f32[1] <= 1.0f &&
                             f32[2] >= 0.0f && f32[2] <= 1.0f && f32[3] >= 0.0f && f32[3] <= 1.0f);
    if (isUnityVec4Inf || isUnityColorSafe) {
        if (outTier1) *outTier1 = YES;
        return YES;
    }

    // Tier 2: static UI/TMP/game Color/Vector4/Quaternion with strict clean IEEE-754 float lanes (no packed ints/flags)
    for (int i = 0; i < 4; ++i) {
        uint32_t ab = u32[i] & 0x7fffffffU;
        if (ab != 0U && (ab < 0x38800000U || ab > 0x461c4000U)) return NO; // reject denorm ints / NaN / Inf / huge
    }
    uint64_t words2[2] = {0, 0};
    if (!FFProcMemRead(sf + gi->vecOff, words2, sizeof(words2)) ||
        memcmp(words, words2, sizeof(words)) != 0) {
        return NO;
    }
    return YES;
}

static void FFProbeResidentGadgetsViaImgs(const FFMachORanges *mr,
                                          uint64_t isPatchedFn,
                                          const uint64_t *modMethodPtrs,
                                          const uint32_t *modMethodCounts,
                                          const BOOL *modIsCore,
                                          int modCnt,
                                          FFGameOffsets *ioOffsets,
                                          void (^logger)(NSString *)) {
    if (!mr || !modMethodPtrs || !modMethodCounts || !modIsCore || modCnt <= 0 || !ioOffsets) return;
    if (ioOffsets->zeroFloatGadgetFn != 0 && ioOffsets->silentGadgetFn != 0) return;

    static uint64_t sResUF = 0;
    static int sResPass = 0;
    static int sResMod = 0;
    static uint32_t sResIdx = 0;
    static double sResLastSec = 0.0;
    static uint64_t sResZeroSecFn = 0;
    static uint64_t sResTier2Fn = 0;
    static FFVec4GadgetInfo sResTier2Info = {0};

    if (sResUF != mr->ufBase) {
        sResUF = mr->ufBase;
        sResPass = 0;
        sResMod = 0;
        sResIdx = 0;
        sResLastSec = 0.0;
        sResZeroSecFn = 0;
        sResTier2Fn = 0;
        memset(&sResTier2Info, 0, sizeof(sResTier2Info));
    }

    double nowSec = [NSDate date].timeIntervalSince1970;
    if (sResLastSec > 0.0 && (nowSec - sResLastSec) < 1.8) return;
    sResLastSec = nowSec;

    uint64_t coldPages[32] = {0};
    int coldNext = 0;
    uint32_t checkedResident = 0;
    uint32_t skippedCold = 0;
    uint32_t decodedStatic = 0;
    uint32_t rejStatic = 0;
    uint64_t prevFn = 0;

    for (; sResPass < 2; ++sResPass, sResMod = 0, sResIdx = 0) {
        for (; sResMod < modCnt; ++sResMod, sResIdx = 0) {
            if ((sResPass == 0 && !modIsCore[sResMod]) || (sResPass == 1 && modIsCore[sResMod])) continue;
            uint32_t mCnt = modMethodCounts[sResMod];
            uint64_t mPtrBase = modMethodPtrs[sResMod];
            if (!mPtrBase || mCnt == 0) continue;

            while (sResIdx < mCnt) {
                uint32_t batch = ((mCnt - sResIdx) < 512U) ? (mCnt - sResIdx) : 512U;
                uint64_t ptrs[512] = {0};
                if (!FFProcMemRead(mPtrBase + (uint64_t)sResIdx * 8ULL, ptrs, (size_t)batch * sizeof(uint64_t))) {
                    sResIdx += batch;
                    continue;
                }
                for (uint32_t bi = 0; bi < batch; ++bi, ++sResIdx) {
                    if (ioOffsets->zeroFloatGadgetFn != 0 && ioOffsets->silentGadgetFn != 0) break;
                    if (checkedResident >= 2500U ||
                        ([NSDate date].timeIntervalSince1970 - nowSec) >= 0.055) {
                        if (ioOffsets->zeroFloatGadgetFn == 0 && sResZeroSecFn != 0 && sResPass > 0) {
                            ioOffsets->zeroFloatGadgetFn = sResZeroSecFn;
                            FFLog(logger, @"[ZeroFloatProbe-Res] voff=%#x orig=%#llx -> gadget=%#llx",
                                  ioOffsets->weaponScatterVtableOffset, ioOffsets->weaponOrigScatterFn, sResZeroSecFn);
                        }
                        if (ioOffsets->silentGadgetFn == 0 && sResTier2Fn != 0 && sResPass > 0) {
                            ioOffsets->silentGadgetFn = sResTier2Fn;
                            ioOffsets->silentGadgetMode = sResTier2Info.mode;
                            ioOffsets->silentGadgetPtrOff = sResTier2Info.ptrOff;
                            ioOffsets->silentGadgetVecOff = sResTier2Info.vecOff;
                            ioOffsets->silentGadgetStaticTiRVA = sResTier2Info.staticTiRVA;
                            FFLog(logger, @"[SilentProbe-Res2] voff=%#x -> gadget=%#llx vec=%#x tiRVA=%#llx",
                                  ioOffsets->weaponAimVtableOffset, sResTier2Fn,
                                  sResTier2Info.vecOff, (unsigned long long)sResTier2Info.staticTiRVA);
                        }
                        if (ioOffsets->silentGadgetFn == 0) {
                            FFLog(logger, @"[SilentProbe-ResDbg] pass=%d mod=%d idx=%u/%u res=%u cold=%u dec=%u rej=%u t2=%d",
                                  sResPass, sResMod, sResIdx, mCnt, checkedResident, skippedCold, decodedStatic, rejStatic,
                                  sResTier2Fn ? 1 : 0);
                        }
                        return;
                    }

                    uint64_t fn = ptrs[bi] & 0x0000ffffffffffffULL;
                    if (fn > 0 && fn < 0x10000000ULL) fn += mr->ufBase;
                    if (fn == prevFn || fn < mr->textStart || fn + 8ULL > mr->textEnd) continue;
                    prevFn = fn;

                    uint64_t page = fn & ~0x3fffULL;
                    BOOL knownCold = NO;
                    for (int ci = 0; ci < 32; ++ci) {
                        if (coldPages[ci] == page) { knownCold = YES; break; }
                    }
                    if (knownCold) { skippedCold++; continue; }

                    uint32_t hdr[32] = {0};
                    if (!FFProcMemRead(fn, hdr, sizeof(hdr))) {
                        coldPages[coldNext++ & 31] = page;
                        skippedCold++;
                        continue;
                    }
                    checkedResident++;

                    if (ioOffsets->zeroFloatGadgetFn == 0) {
                        if (hdr[0] == 0x1e2703e0U && hdr[1] == 0xd65f03c0U) {
                            ioOffsets->zeroFloatGadgetFn = fn;
                            FFLog(logger, @"[ZeroFloatProbe-Res] voff=%#x orig=%#llx -> gadget=%#llx",
                                  ioOffsets->weaponScatterVtableOffset, ioOffsets->weaponOrigScatterFn, fn);
                        } else if (!sResZeroSecFn &&
                                   (hdr[0] == 0x2f00e400U || hdr[0] == 0x4f00e400U) &&
                                   hdr[1] == 0xd65f03c0U) {
                            sResZeroSecFn = fn;
                        }
                    }

                    if (ioOffsets->silentGadgetFn == 0) {
                        BOOL hasAdr = NO;
                        for (int hi = 0; hi < 32; ++hi) {
                            uint32_t h = hdr[hi];
                            if ((h & 0x9f000000U) == 0x90000000U ||
                                (h & 0x9f000000U) == 0x10000000U ||
                                (hi <= 2 && (h & 0xfc000000U) == 0x14000000U)) {
                                hasAdr = YES;
                                break;
                            }
                            if (h == 0xd65f03c0U) break;
                        }
                        if (!hasAdr) continue;

                        FFVec4GadgetInfo gi = {0};
                        BOOL decOK = FFTryDecodeVec4GetterGadgetEx(fn, mr, isPatchedFn, 0, 0, NULL, NULL, &gi);
                        if (!decOK) {
                            decOK = FFTryDecodeSimpleStaticVec4Q(hdr, 32, fn, mr, &gi);
                        }
                        if (decOK && gi.mode == 3 && gi.staticTiRVA != 0) {
                            BOOL ifixOK = !gi.usedIFix;
                            if (gi.usedIFix && isPatchedFn != 0) {
                                int uStat = FFCheckIFixMethodUnpatched(isPatchedFn, mr, gi.ifixId, gi.hasIfixId, logger);
                                ifixOK = (uStat >= 0);
                            }
                            if (ifixOK) {
                                decodedStatic++;
                                BOOL isTier1 = NO;
                                if (FFIsLiveStatic4FSafe(mr->ufBase, &gi, gi.usedIFix, &isTier1)) {
                                    if (isTier1 && !gi.usedIFix) {
                                        ioOffsets->silentGadgetFn = fn;
                                        ioOffsets->silentGadgetMode = gi.mode;
                                        ioOffsets->silentGadgetPtrOff = gi.ptrOff;
                                        ioOffsets->silentGadgetVecOff = gi.vecOff;
                                        ioOffsets->silentGadgetStaticTiRVA = gi.staticTiRVA;
                                        FFLog(logger, @"[SilentProbe-Res1] voff=%#x orig=%#llx -> gadget=%#llx vec=%#x tiRVA=%#llx ifix=0",
                                              ioOffsets->weaponAimVtableOffset, ioOffsets->weaponOrigAimFn,
                                              fn, gi.vecOff, (unsigned long long)gi.staticTiRVA);
                                    } else if (!sResTier2Fn || (sResTier2Info.usedIFix && !gi.usedIFix)) {
                                        sResTier2Fn = fn;
                                        sResTier2Info = gi;
                                    }
                                } else {
                                    rejStatic++;
                                }
                            }
                        }
                    }
                }
                if (ioOffsets->zeroFloatGadgetFn != 0 && ioOffsets->silentGadgetFn != 0) return;
            }
        }
    }

    // Wrap around if entire module list scanned so subsequent matches still catch lazily initialized classes
    sResPass = 0;
    sResMod = 0;
    sResIdx = 0;
    if (ioOffsets->zeroFloatGadgetFn == 0 && sResZeroSecFn != 0) {
        ioOffsets->zeroFloatGadgetFn = sResZeroSecFn;
        FFLog(logger, @"[ZeroFloatProbe-Res] voff=%#x orig=%#llx -> gadget=%#llx",
              ioOffsets->weaponScatterVtableOffset, ioOffsets->weaponOrigScatterFn, sResZeroSecFn);
    }
    if (ioOffsets->silentGadgetFn == 0 && sResTier2Fn != 0) {
        ioOffsets->silentGadgetFn = sResTier2Fn;
        ioOffsets->silentGadgetMode = sResTier2Info.mode;
        ioOffsets->silentGadgetPtrOff = sResTier2Info.ptrOff;
        ioOffsets->silentGadgetVecOff = sResTier2Info.vecOff;
        ioOffsets->silentGadgetStaticTiRVA = sResTier2Info.staticTiRVA;
        FFLog(logger, @"[SilentProbe-Res2] voff=%#x orig=%#llx -> gadget=%#llx vec=%#x tiRVA=%#llx",
              ioOffsets->weaponAimVtableOffset, ioOffsets->weaponOrigAimFn,
              sResTier2Fn, sResTier2Info.vecOff, (unsigned long long)sResTier2Info.staticTiRVA);
    }
    if (ioOffsets->silentGadgetFn == 0) {
        FFLog(logger, @"[SilentProbe-ResDbg] eof res=%u cold=%u dec=%u rej=%u",
              checkedResident, skippedCold, decodedStatic, rejStatic);
    }
}

static BOOL FFTryDecodeZeroFloatGadget(uint64_t fnAddr) {
    if (!fnAddr) return NO;
    uint32_t insns[8] = {0};
    if (!FFProcMemReadRetry(fnAddr, insns, 4 * sizeof(uint32_t))) return NO;
    (void)FFProcMemReadRetry(fnAddr + 4 * sizeof(uint32_t), insns + 4, 4 * sizeof(uint32_t));
    BOOL zeroedS0 = NO;
    for (int i = 0; i < 8; ++i) {
        uint32_t ins = insns[i];
        if ((ins & 0xfffff01fU) == 0xd503201fU ||
            ins == 0xd50323bfU || ins == 0xd50323ffU) { // HINT / BTI / NOP / PACIASP / AUTIASP
            continue;
        }
        if (ins == 0x2f00e400U || ins == 0x6f00e400U || // movi d0, #0 / movi v0.2d, #0
            ins == 0x0f00e400U || ins == 0x4f00e400U || // movi v0.8b, #0 / movi v0.16b, #0
            ins == 0x0f000400U || ins == 0x4f000400U || // movi v0.2s, #0 / movi v0.4s, #0
            ins == 0x0f008400U || ins == 0x4f008400U || // movi v0.4h, #0 / movi v0.8h, #0
            ins == 0x1e2703e0U || ins == 0x9e6703e0U || // fmov s0, wzr / fmov d0, xzr
            ins == 0x2e201c00U || ins == 0x6e201c00U || // eor v0.8b / eor v0.16b
            ins == 0x0e040fe0U || ins == 0x4e040fe0U || ins == 0x4e080fe0U) { // dup v0, wzr/xzr
            zeroedS0 = YES;
            continue;
        }
        if (ins == 0xd65f03c0U || ins == 0xd65f0fffU || ins == 0xd65f0bffU) { // ret / retaa / retab
            return zeroedS0;
        }
        return NO;
    }
    return NO;
}

static BOOL FFTryDecodeVoidRetGadget(uint64_t fnAddr) {
    if (!fnAddr) return NO;
    uint32_t insns[4] = {0};
    if (!FFProcMemReadRetry(fnAddr, insns, sizeof(insns))) return NO;
    for (int i = 0; i < 4; ++i) {
        uint32_t ins = insns[i];
        if ((ins & 0xfffff01fU) == 0xd503201fU ||
            ins == 0xd50323bfU || ins == 0xd50323ffU) {
            continue;
        }
        if (ins == 0xd65f03c0U || ins == 0xd65f0fffU || ins == 0xd65f0bffU) {
            return YES;
        }
        return NO;
    }
    return NO;
}

static void FFResolveSilentAimAndAmmoOffsets(const FFIL2CPPContext *ctx,
                                             const FFMachORanges *mr,
                                             uint32_t attrTid,
                                             uint32_t weaponTid,
                                             uint32_t bmpiTid,
                                             uint32_t jkcdTid,
                                             uint32_t cbepTid,
                                             FFGameOffsets *ioOffsets,
                                             void (^logger)(NSString *)) {
    if (!ctx || !mr || !ioOffsets) return;

    // 1. Resolve No Reload / Infinite Ammo offsets dynamically
    if (attrTid != UINT32_MAX) {
        uint32_t fRnc = FFFindFieldOffsetInType(ctx, attrTid, "ReloadNoConsumeAmmoclip", NULL);
        if (fRnc != UINT32_MAX && fRnc >= 0x10 && fRnc < 0x1000) ioOffsets->attrReloadNoConsumeOffset = fRnc;
        uint32_t fSnr = FFFindFieldOffsetInType(ctx, attrTid, "ShootNoReload", NULL);
        if (fSnr != UINT32_MAX && fSnr >= 0x10 && fSnr < 0x1000) ioOffsets->attrShootNoReloadOffset = fSnr;
        if (!ioOffsets->fnAttrGetIsAmmoFree)
            ioOffsets->fnAttrGetIsAmmoFree = FFFindACMethodAddr(ctx, mr->ufBase, attrTid, "get_IsAmmoFree", 0);
        if (!ioOffsets->fnAttrSetIsAmmoFree)
            ioOffsets->fnAttrSetIsAmmoFree = FFFindACMethodAddr(ctx, mr->ufBase, attrTid, "set_IsAmmoFree", 1);

        uint32_t afOff = ioOffsets->fnAttrGetIsAmmoFree
            ? FFExtractGetterFieldOffset(ioOffsets->fnAttrGetIsAmmoFree, YES, NO) : 0;
        if (!afOff && ioOffsets->fnAttrSetIsAmmoFree)
            afOff = FFExtractSetterFieldOffset(ioOffsets->fnAttrSetIsAmmoFree, YES);
        if (afOff >= 0x10 && afOff < 0x1000 && FFIsTypeFieldWithTType(ctx, attrTid, afOff, 0x02U)) {
            ioOffsets->attrIsAmmoFreeOffset = afOff;
        }
    }

    if (weaponTid != UINT32_MAX) {
        if (!ioOffsets->fnWpnGetCurAmmo)
            ioOffsets->fnWpnGetCurAmmo = FFFindACMethodAddr(ctx, mr->ufBase, weaponTid, "DCFCKMEABNH", 0);
        if (!ioOffsets->fnWpnSetCurAmmo)
            ioOffsets->fnWpnSetCurAmmo = FFFindACMethodAddr(ctx, mr->ufBase, weaponTid, "CCABODGNBBG", 1);
        uint32_t ammoOff = ioOffsets->fnWpnGetCurAmmo
            ? FFExtractGetterFieldOffset(ioOffsets->fnWpnGetCurAmmo, NO, NO) : 0;
        if (!ammoOff && ioOffsets->fnWpnSetCurAmmo)
            ammoOff = FFExtractSetterFieldOffset(ioOffsets->fnWpnSetCurAmmo, NO);
        if (ammoOff >= 0x10 && ammoOff < 0x1000 && FFIsTypeFieldWithTType(ctx, weaponTid, ammoOff, 0x08U)) {
            ioOffsets->weaponCurAmmoOffset = ammoOff;
        }

        // 2. Resolve LLKBKJNHFAO::AMLKJPOJPCL (vtable + 0xd88) & IAAJBIOHJBG (vtable + 0xfa8)
        uint32_t aimRetIdx = UINT32_MAX, aimSlot = UINT32_MAX;
        uint64_t amlFn = FFFindACMethodWithSlot(ctx, mr->ufBase, weaponTid, "AMLKJPOJPCL", 0, &aimRetIdx, &aimSlot);
        if (amlFn) {
            ioOffsets->weaponOrigAimFn = amlFn;
            if (aimSlot != UINT32_MAX && aimSlot < 512) {
                ioOffsets->weaponAimVtableOffset = 0x138U + aimSlot * 16U;
            }
        }
        uint32_t scRetIdx = UINT32_MAX, scSlot = UINT32_MAX;
        uint64_t scFn = FFFindACMethodWithSlot(ctx, mr->ufBase, weaponTid, "IAAJBIOHJBG", 1, &scRetIdx, &scSlot);
        if (scFn) {
            ioOffsets->weaponOrigScatterFn = scFn;
            if (scSlot != UINT32_MAX && scSlot < 512) {
                ioOffsets->weaponScatterVtableOffset = 0x138U + scSlot * 16U;
            }
        }
        uint32_t kglRetIdx = UINT32_MAX, kglSlot = UINT32_MAX;
        uint64_t kglFn = FFFindACMethodWithSlot(ctx, mr->ufBase, weaponTid, "KGLCPMPEILO", 0, &kglRetIdx, &kglSlot);
        uint32_t kglRT = 0;
        if (kglFn && kglSlot != UINT32_MAX && kglSlot < 512 &&
            kglRetIdx != UINT32_MAX && FFReadIl2CppTypeInfo(ctx, kglRetIdx, &kglRT, NULL) && kglRT == 0x0cU) {
            ioOffsets->weaponOrigScatterKglFn = kglFn;
            ioOffsets->weaponScatterKglVtableOffset = 0x138U + kglSlot * 16U;
        }
        uint32_t loejRetIdx = UINT32_MAX, loejSlot = UINT32_MAX;
        uint64_t loejFn = FFFindACMethodWithSlot(ctx, mr->ufBase, weaponTid, "LOEJLCIIFJO", 0, &loejRetIdx, &loejSlot);
        uint32_t loejRT = 0;
        if (loejFn && loejSlot != UINT32_MAX && loejSlot < 512 &&
            loejRetIdx != UINT32_MAX && FFReadIl2CppTypeInfo(ctx, loejRetIdx, &loejRT, NULL) && loejRT == 0x0cU) {
            ioOffsets->weaponOrigScatterLoejFn = loejFn;
            ioOffsets->weaponScatterLoejVtableOffset = 0x138U + loejSlot * 16U;
        }
        if (!ioOffsets->weaponLgbkFn) {
            ioOffsets->weaponLgbkFn = FFFindACMethodAddr(ctx, mr->ufBase, weaponTid, "LGBKKKEAOEF", 0);
        }
        if (ioOffsets->weaponLgbkFn && ioOffsets->weaponAimVtableOffset == 0) {
            uint32_t lgIns[384] = {0};
            uint32_t lgCnt = 0;
            for (uint32_t off = 0; off < 384U; off += 64U) {
                if (!FFProcMemReadRetry(ioOffsets->weaponLgbkFn + (uint64_t)off * 4ULL,
                                        lgIns + off, 64U * sizeof(uint32_t))) {
                    break;
                }
                lgCnt = off + 64U;
            }
            for (uint32_t i = 0; i + 3 < lgCnt; ++i) {
                // ldr x9, [x8, #voff]; ldr x1, [x8, #(voff+8)]; mov x0, x19; blr x9
                if ((lgIns[i] & 0xffc003ffU) == 0xf9400109U &&
                    (lgIns[i + 1] & 0xffc003ffU) == 0xf9400101U &&
                    lgIns[i + 2] == 0xaa1303e0U &&
                    lgIns[i + 3] == 0xd63f0120U) {
                    uint32_t v0 = ((lgIns[i] >> 10) & 0xfffU) * 8U;
                    uint32_t v1 = ((lgIns[i + 1] >> 10) & 0xfffU) * 8U;
                    if (v1 == v0 + 8U && v0 >= 0x138U && v0 < 0x2000U) {
                        ioOffsets->weaponAimVtableOffset = v0;
                        break;
                    }
                }
            }
        }
    }

    // 2b. Verify MMEKAHLMNPB ray-scatter virtual slots (+0x1e8 EPKKNLCIBGO dir modifier, +0x278 AILMANIELEA scatter)
    uint32_t mmekTid = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "MMEKAHLMNPB");
    if (mmekTid != UINT32_MAX && ctx->assemblyCSharpMethodPtrs) {
        uint32_t mu[24] = {0};
        if (FFReadTypeDef(ctx, mmekTid, mu)) {
            uint32_t mStart = mu[9], mCnt = mu[16] & 0xffffU;
            uint32_t slot1 = (ioOffsets->mmekScatterVtableOff1 >= 0x138U) ? ((ioOffsets->mmekScatterVtableOff1 - 0x138U) / 16U) : 11U;
            uint32_t slot2 = (ioOffsets->mmekScatterVtableOff2 >= 0x138U) ? ((ioOffsets->mmekScatterVtableOff2 - 0x138U) / 16U) : 20U;
            for (uint32_t mk = 0; mk < mCnt && mStart != 0xffffffffU; ++mk) {
                uint32_t m[10] = {0};
                if (!FFReadMethodDef(ctx, mStart + mk, m)) break;
                uint32_t slot = m[9] & 0xffffU;
                if (slot != slot1 && slot != slot2) continue;
                uint32_t rtt = 0;
                if (!FFReadIl2CppTypeInfo(ctx, m[2], &rtt, NULL) || rtt != 0x01U) continue;
                uint32_t rid = m[7] & 0xffffffU;
                if (rid < 1 || rid > ctx->assemblyCSharpMethodCount) continue;
                uint64_t ptr = 0;
                if (!FFProcReadU64Retry(ctx->assemblyCSharpMethodPtrs + (uint64_t)(rid - 1) * 8ULL, &ptr)) continue;
                if (ptr > 0 && ptr < 0x10000000ULL) ptr += mr->ufBase;
                if (ptr < mr->textStart || ptr >= mr->textEnd) continue;
                if (slot == slot1) ioOffsets->mmekOrigScatterFn1 = ptr;
                else if (slot == slot2) ioOffsets->mmekOrigScatterFn2 = ptr;
            }
        }
    }

    if (ioOffsets->silentGadgetFn != 0 && ioOffsets->zeroFloatGadgetFn != 0 && ioOffsets->voidRetGadgetFn != 0) return;

    // 3. Locate UnityEngine / third-party / Assembly-CSharp codegen image ranges for gadget discovery
    uint32_t quatTid  = FFFindTypeDef(ctx, "UnityEngine", "Quaternion");
    uint32_t vec4Tid  = FFFindTypeDef(ctx, "UnityEngine", "Vector4");
    uint32_t colorTid = FFFindTypeDef(ctx, "UnityEngine", "Color");
    uint32_t rectTid  = FFFindTypeDef(ctx, "UnityEngine", "Rect");
    uint32_t planeTid = FFFindTypeDef(ctx, "UnityEngine", "Plane");
    uint32_t f4Tid    = FFFindTypeDef(ctx, "Unity.Mathematics", "float4");
    uint32_t mqTid    = FFFindTypeDef(ctx, "Unity.Mathematics", "quaternion");
    uint32_t snv4Tid  = FFFindTypeDef(ctx, "System.Numerics", "Vector4");
    uint32_t snqTid   = FFFindTypeDef(ctx, "System.Numerics", "Quaternion");

    enum { MAX_CG_IMGS = 64 };
    static FFCodeGenImg sCachedImgs[MAX_CG_IMGS] = {0};
    static int sCachedImgCnt = 0;
    static uint64_t sCachedImgUFBase = 0;
    static uint64_t sCachedIsPatchedFn = 0;
    static uint64_t sCachedIsPatchedUFBase = 0;

    FFCodeGenImg imgs[MAX_CG_IMGS] = {0};
    int imgCnt = 0;
    uint32_t playerTid = FFFindTypeDef(ctx, "COW.GamePlay", "Player");
    static const char *const kPriorityImgs[] = {
        "UnityEngine.CoreModule.dll",
        "UnityEngine.UI.dll",
        "UnityEngine.UIModule.dll",
        "Unity.TextMeshPro.dll",
        "UnityEngine.IMGUIModule.dll",
        "UnityEngine.AnimationModule.dll",
        "UnityEngine.ParticleSystemModule.dll",
        "UnityEngine.TextRenderingModule.dll",
        "UnityEngine.PhysicsModule.dll",
        "UnityEngine.dll",
        "GCommon.dll",
        "Assembly-CSharp-firstpass.dll",
        "Assembly-CSharp.dll"
    };
    uint64_t upperBound = MAX(mr->dataEnd, mr->dataConstEnd);
    BOOL acCovered = NO;
    if (sCachedImgUFBase == mr->ufBase && sCachedImgCnt >= 3) {
        imgCnt = sCachedImgCnt;
        memcpy(imgs, sCachedImgs, (size_t)imgCnt * sizeof(FFCodeGenImg));
        acCovered = YES;
    } else if (ctx->imgOff && ctx->imgCount > 0 && ctx->imgCount <= 512) {
        // Two passes: pass 0 adds priority Unity/UI/TMP/GCommon/AC modules first; pass 1 adds any other validated cgModules
        for (int imgPass = 0; imgPass < 2 && imgCnt < MAX_CG_IMGS; ++imgPass) {
            for (uint32_t ii = 0; ii < ctx->imgCount && imgCnt < MAX_CG_IMGS; ++ii) {
                uint32_t im[10] = {0};
                if (!FFProcMemReadRetry(ctx->metaBase + ctx->imgOff + (uint64_t)ii * 40ULL, im, sizeof(im))) break;
                if (im[3] == 0 || im[2] + im[3] > ctx->tdCount) continue;
                char iname[128] = {0};
                const char *nm = FFMetaCStr(ctx, im[0], iname, sizeof(iname));
                if (!nm[0]) continue;
                BOOL isPriority = NO;
                BOOL isAC = (strcmp(nm, "Assembly-CSharp.dll") == 0);
                for (size_t ti = 0; ti < sizeof(kPriorityImgs) / sizeof(kPriorityImgs[0]); ++ti) {
                    if (strcmp(nm, kPriorityImgs[ti]) == 0) {
                        isPriority = YES;
                        break;
                    }
                }
                if ((imgPass == 0 && !isPriority) || (imgPass == 1 && isPriority)) continue;
                if (isAC && playerTid != UINT32_MAX && (playerTid < im[2] || playerTid >= im[2] + im[3])) {
                    continue;
                }
                BOOL isCore = (!isAC && (strncmp(nm, "Unity", 5) == 0 || strcmp(nm, "GCommon.dll") == 0 ||
                                         strcmp(nm, "Assembly-CSharp-firstpass.dll") == 0));

                uint32_t mcnt = 0;
                uint64_t mptrs = 0;
                for (uint32_t ci = 0; ci < ctx->cgModuleCount; ++ci) {
                    if (strcmp(ctx->cgModules[ci].name, nm) == 0) {
                        mcnt = ctx->cgModules[ci].methodCount;
                        mptrs = ctx->cgModules[ci].methodPtrs;
                        break;
                    }
                }
                if ((mcnt == 0 || mptrs == 0) && isPriority) {
                    uint64_t sPtr = FFFindCStringInRange(mr->cstringStart, mr->cstringEnd, nm);
                    if (!sPtr) {
                        FFProcMemFlushTLB();
                        sPtr = FFFindCStringInRange(mr->cstringStart, mr->cstringEnd, nm);
                    }
                    while (sPtr && mcnt == 0) {
                        uint64_t ranges[2][2] = {{mr->dataConstStart, mr->dataConstEnd}, {mr->dataStart, mr->dataEnd}};
                        for (int ri = 0; ri < 2 && mcnt == 0; ++ri) {
                            uint64_t sc = ranges[ri][0], se = ranges[ri][1];
                            while (sc && sc + 8 <= se) {
                                uint64_t cgm = FFFindU64InRange(sc, se, sPtr, 8);
                                if (!cgm) break;
                                uint32_t cCnt = 0;
                                uint64_t cPtrs = 0;
                                if (FFValidateCodeGenModule(cgm, mr, upperBound, &cCnt, &cPtrs) && cCnt > 10U) {
                                    mcnt = cCnt;
                                    mptrs = cPtrs;
                                    break;
                                }
                                sc = cgm + 8;
                            }
                        }
                        if (mcnt == 0 && sPtr + strlen(nm) + 1 < mr->cstringEnd) {
                            sPtr = FFFindCStringInRange(sPtr + 1, mr->cstringEnd, nm);
                        } else {
                            break;
                        }
                    }
                }
                if (mcnt > 10U && mcnt <= 1000000U && mptrs >= mr->ufBase && mptrs < upperBound) {
                    BOOL dup = NO;
                    for (int di = 0; di < imgCnt; ++di) {
                        if (imgs[di].methodPtrs == mptrs) { dup = YES; break; }
                    }
                    if (!dup) {
                        imgs[imgCnt].typeStart = im[2];
                        imgs[imgCnt].typeEnd = im[2] + im[3];
                        imgs[imgCnt].methodPtrs = mptrs;
                        imgs[imgCnt].methodCount = mcnt;
                        imgs[imgCnt].isCoreUnity = isCore;
                        if (isAC) acCovered = YES;
                        imgCnt++;
                    }
                }
            }
        }
        if (imgCnt >= 3) {
            sCachedImgUFBase = mr->ufBase;
            sCachedImgCnt = imgCnt;
            memcpy(sCachedImgs, imgs, (size_t)imgCnt * sizeof(FFCodeGenImg));
        }
    }
    if (!acCovered && ctx->assemblyCSharpMethodPtrs &&
        ctx->assemblyCSharpMethodCount > 0 && ctx->assemblyCSharpMethodCount <= 1000000U &&
        imgCnt < MAX_CG_IMGS) {
        imgs[imgCnt].typeStart = 0;
        imgs[imgCnt].typeEnd = ctx->tdCount;
        imgs[imgCnt].methodPtrs = ctx->assemblyCSharpMethodPtrs;
        imgs[imgCnt].methodCount = ctx->assemblyCSharpMethodCount;
        imgs[imgCnt].isCoreUnity = NO;
        imgCnt++;
    }
    if (imgCnt == 0) return;

    // 3a. Fast-path Zero-Float & Void-Ret leaf gadgets in signed __TEXT for No Spread vtable redirects
    uint32_t typeCap = (ctx->typesCount > 0) ? ctx->typesCount : 500000U;
    if (ioOffsets->zeroFloatGadgetFn == 0 || ioOffsets->voidRetGadgetFn == 0) {
        // Prefer UnityEngine.UI / CoreModule (hot in RAM) before Assembly-CSharp
        for (int pass = 0; pass < 2 && (ioOffsets->zeroFloatGadgetFn == 0 || ioOffsets->voidRetGadgetFn == 0); ++pass) {
            for (int imIdx = 0; imIdx < imgCnt && (ioOffsets->zeroFloatGadgetFn == 0 || ioOffsets->voidRetGadgetFn == 0); ++imIdx) {
                const FFCodeGenImg *img = &imgs[imIdx];
                if ((pass == 0 && !img->isCoreUnity) || (pass == 1 && img->isCoreUnity)) continue;
                uint32_t maxTypes = img->typeEnd;
                for (uint32_t tid = img->typeStart; tid < maxTypes && (ioOffsets->zeroFloatGadgetFn == 0 || ioOffsets->voidRetGadgetFn == 0); ++tid) {
                    uint32_t u[24] = {0};
                    if (!FFReadTypeDef(ctx, tid, u)) continue;
                    uint32_t mStart = u[9], mCnt = u[16] & 0xffffU;
                    if (mStart == 0xffffffffU || mCnt == 0) continue;
                    for (uint32_t k = 0; k < mCnt && (ioOffsets->zeroFloatGadgetFn == 0 || ioOffsets->voidRetGadgetFn == 0); ++k) {
                        uint32_t m[10] = {0};
                        if (!FFReadMethodDef(ctx, mStart + k, m)) break;
                        uint32_t pcnt = (m[9] >> 16) & 0xffU;
                        uint32_t retType = m[2]; // Il2CppMethodDefinition.returnType is m[2]
                        if (retType >= typeCap) continue;
                        BOOL wantZero = (ioOffsets->zeroFloatGadgetFn == 0 && pcnt <= 1U);
                        BOOL wantVoid = (ioOffsets->voidRetGadgetFn == 0 && pcnt <= 4U);
                        if (!wantZero && !wantVoid) continue;
                        uint32_t rtt = 0;
                        if (!FFReadIl2CppTypeInfo(ctx, retType, &rtt, NULL)) continue;
                        if (!((wantZero && rtt == 0x0cU) || (wantVoid && rtt == 0x01U))) continue;
                        uint32_t rid = m[7] & 0xffffffU;
                        if (rid < 1 || rid > img->methodCount) continue;
                        uint64_t fn = 0;
                        if (!FFProcReadU64Retry(img->methodPtrs + (uint64_t)(rid - 1) * 8ULL, &fn)) continue;
                        if (fn > 0 && fn < 0x10000000ULL) fn += mr->ufBase;
                        if (fn < mr->textStart || fn >= mr->textEnd) continue;
                        if (wantZero && rtt == 0x0cU && FFTryDecodeZeroFloatGadget(fn)) {
                            ioOffsets->zeroFloatGadgetFn = fn;
                            FFLog(logger, @"[ZeroFloatProbe] voff=%#x orig=%#llx -> gadget=%#llx",
                                  ioOffsets->weaponScatterVtableOffset, ioOffsets->weaponOrigScatterFn, fn);
                        } else if (wantVoid && rtt == 0x01U && FFTryDecodeVoidRetGadget(fn)) {
                            ioOffsets->voidRetGadgetFn = fn;
                            FFLog(logger, @"[VoidRetProbe] mmek1=%#x orig1=%#llx mmek2=%#x orig2=%#llx -> gadget=%#llx",
                                  ioOffsets->mmekScatterVtableOff1, ioOffsets->mmekOrigScatterFn1,
                                  ioOffsets->mmekScatterVtableOff2, ioOffsets->mmekOrigScatterFn2, fn);
                        }
                    }
                }
            }
        }
    }

    uint64_t resModPtrs[MAX_CG_IMGS] = {0};
    uint32_t resModCnts[MAX_CG_IMGS] = {0};
    BOOL resModCore[MAX_CG_IMGS] = {0};
    int resModN = (imgCnt < MAX_CG_IMGS) ? imgCnt : MAX_CG_IMGS;
    for (int i = 0; i < resModN; ++i) {
        resModPtrs[i] = imgs[i].methodPtrs;
        resModCnts[i] = imgs[i].methodCount;
        resModCore[i] = imgs[i].isCoreUnity;
    }

    uint64_t isPatchedFn = (sCachedIsPatchedUFBase == mr->ufBase) ? sCachedIsPatchedFn : 0;
    if (!isPatchedFn) {
        uint32_t ifixTid = FFFindTypeDef(ctx, "IFix", "WrappersManagerImpl");
        if (ifixTid != UINT32_MAX) {
            isPatchedFn = FFFindACMethodAddr(ctx, mr->ufBase, ifixTid, "IsPatched", 1);
            if (!isPatchedFn) {
                FFProcMemFlushTLB();
                isPatchedFn = FFFindACMethodAddr(ctx, mr->ufBase, ifixTid, "IsPatched", 1);
            }
        }
        if (!isPatchedFn) {
            isPatchedFn = FFInferIsPatchedFnFallback(mr, ioOffsets, resModPtrs, resModCnts, resModCore, resModN);
        }
        if (isPatchedFn) {
            sCachedIsPatchedUFBase = mr->ufBase;
            sCachedIsPatchedFn = isPatchedFn;
        }
    }

    if (ioOffsets->silentGadgetFn != 0) {
        if (ioOffsets->zeroFloatGadgetFn == 0) {
            FFProbeResidentGadgetsViaImgs(mr, isPatchedFn, resModPtrs, resModCnts, resModCore, resModN, ioOffsets, logger);
        }
        return;
    }
    if (quatTid == UINT32_MAX && vec4Tid == UINT32_MAX && colorTid == UINT32_MAX &&
        rectTid == UINT32_MAX && planeTid == UINT32_MAX && f4Tid == UINT32_MAX &&
        mqTid == UINT32_MAX && snv4Tid == UINT32_MAX && snqTid == UINT32_MAX) {
        FFProbeResidentGadgetsViaImgs(mr, isPatchedFn, resModPtrs, resModCnts, resModCore, resModN, ioOffsets, logger);
        return;
    }

    // 3b. Fast-path Silent Aim gadget (<0.2ms): resolve live TypeInfo hints via initialized getters (e.g. Vector4.get_zero / Color.get_white)
    //     then decode safe writable static getters (`Vector4::get_negativeInfinity/positiveInfinity`, `Color::get_magenta/cyan/gray/grey`).
    int fastImgHits = 0, fastFnHits = 0, fastDecHits = 0;
    uint32_t fastTids[2] = {vec4Tid, colorTid};
    uint64_t hintTiRVAs[2] = {0, 0};
    uint64_t hintClsPtrs[2] = {0, 0};
    static const char *const kHintGetters[2] = {"get_zero", "get_white"};
    static const char *const kFastVec4Getters[2] = {"get_negativeInfinity", "get_positiveInfinity"};
    static const char *const kFastColorGetters[4] = {"get_magenta", "get_cyan", "get_gray", "get_grey"};
    for (int fti = 0; fti < 2; ++fti) {
        uint32_t ftid = fastTids[fti];
        if (ftid == UINT32_MAX) continue;
        for (int imIdx = 0; imIdx < imgCnt; ++imIdx) {
            const FFCodeGenImg *img = &imgs[imIdx];
            if (!img->isCoreUnity || ftid < img->typeStart || ftid >= img->typeEnd) continue;
            uint32_t vu[24] = {0};
            if (!FFReadTypeDef(ctx, ftid, vu)) continue;
            uint32_t mStart = vu[9], mCnt = vu[16] & 0xffffU;
            if (mStart == 0xffffffffU || mCnt == 0) continue;
            char mnBuf[64] = {0};
            for (uint32_t k = 0; k < mCnt; ++k) {
                uint32_t m[10] = {0};
                if (!FFReadMethodDef(ctx, mStart + k, m)) break;
                if (((m[9] >> 16) & 0xffU) != 0 || (m[8] & 0x0010U) == 0) continue;
                if (strcmp(FFMetaCStr(ctx, m[0], mnBuf, sizeof(mnBuf)), kHintGetters[fti]) != 0) continue;
                uint32_t rid = m[7] & 0xffffffU;
                if (rid < 1 || rid > img->methodCount) continue;
                uint64_t fn = 0;
                if (!FFProcReadU64Retry(img->methodPtrs + (uint64_t)(rid - 1) * 8ULL, &fn)) continue;
                if (fn > 0 && fn < 0x10000000ULL) fn += mr->ufBase;
                if (fn < mr->textStart || fn >= mr->textEnd) continue;
                FFVec4GadgetInfo hgi = {0};
                if (FFTryDecodeVec4GetterGadget(fn, mr, isPatchedFn, &hgi) &&
                    !hgi.usedIFix && hgi.mode == 3 && hgi.staticTiRVA != 0) {
                    uint64_t clsPtr = 0, sf = 0;
                    uint32_t cctor = 0;
                    if (FFProcReadU64Retry(mr->ufBase + hgi.staticTiRVA, &clsPtr)) {
                        clsPtr &= 0x0000ffffffffffffULL;
                        if (clsPtr >= 0x100000000ULL && clsPtr < 0x0000800000000000ULL &&
                            FFProcReadU32Retry(clsPtr + 0xe0U, &cctor) && cctor != 0 &&
                            FFProcReadU64Retry(clsPtr + 0xb8U, &sf) &&
                            (sf & 0x0000ffffffffffffULL) >= 0x100000000ULL) {
                            hintTiRVAs[fti] = hgi.staticTiRVA;
                            hintClsPtrs[fti] = clsPtr;
                        }
                    }
                }
                break;
            }
            break;
        }
    }

    uint32_t fastDbgInsn = 0;
    int fastDbgIdx = -1;
    for (int fti = 0; fti < 2 && ioOffsets->silentGadgetFn == 0; ++fti) {
        uint32_t ftid = fastTids[fti];
        if (ftid == UINT32_MAX) continue;
        for (int imIdx = 0; imIdx < imgCnt && ioOffsets->silentGadgetFn == 0; ++imIdx) {
            const FFCodeGenImg *img = &imgs[imIdx];
            if (!img->isCoreUnity || ftid < img->typeStart || ftid >= img->typeEnd) continue;
            fastImgHits++;
            uint32_t vu[24] = {0};
            if (!FFReadTypeDef(ctx, ftid, vu)) continue;
            uint32_t mStart = vu[9], mCnt = vu[16] & 0xffffU;
            if (mStart == 0xffffffffU || mCnt == 0) continue;
            int nGetters = (fti == 0) ? 2 : 4;
            const char *const *getters = (fti == 0) ? kFastVec4Getters : kFastColorGetters;
            for (int si = 0; si < nGetters && ioOffsets->silentGadgetFn == 0; ++si) {
                char mnBuf[64] = {0};
                for (uint32_t k = 0; k < mCnt; ++k) {
                    uint32_t m[10] = {0};
                    if (!FFReadMethodDef(ctx, mStart + k, m)) break;
                    if (((m[9] >> 16) & 0xffU) != 0 || (m[8] & 0x0010U) == 0) continue;
                    if (strcmp(FFMetaCStr(ctx, m[0], mnBuf, sizeof(mnBuf)), getters[si]) != 0) continue;
                    uint32_t rid = m[7] & 0xffffffU;
                    if (rid < 1 || rid > img->methodCount) continue;
                    uint64_t fn = 0;
                    if (!FFProcReadU64Retry(img->methodPtrs + (uint64_t)(rid - 1) * 8ULL, &fn)) continue;
                    if (fn > 0 && fn < 0x10000000ULL) fn += mr->ufBase;
                    if (fn < mr->textStart || fn >= mr->textEnd) continue;
                    fastFnHits++;
                    FFVec4GadgetInfo gi = {0};
                    uint32_t failInsn = 0;
                    int failIdx = -1;
                    if (FFTryDecodeVec4GetterGadgetEx(fn, mr, isPatchedFn, hintTiRVAs[fti], hintClsPtrs[fti],
                                                      &failInsn, &failIdx, &gi) &&
                        !gi.usedIFix && gi.mode == 3 && gi.staticTiRVA != 0 && gi.vecOff <= 0x2000U) {
                        fastDecHits++;
                        uint64_t clsPtr = 0, sf = 0;
                        uint32_t cctor = 0;
                        uint64_t words[2] = {0, 0};
                        if (FFProcReadU64Retry(mr->ufBase + gi.staticTiRVA, &clsPtr)) {
                            clsPtr &= 0x0000ffffffffffffULL;
                            if (clsPtr >= 0x100000000ULL && clsPtr < 0x0000800000000000ULL &&
                                FFProcReadU32Retry(clsPtr + 0xe0U, &cctor) && cctor != 0 &&
                                FFProcReadU64Retry(clsPtr + 0xb8U, &sf)) {
                                sf &= 0x0000ffffffffffffULL;
                                if (sf >= 0x100000000ULL && sf < 0x0000800000000000ULL &&
                                    FFProcMemReadRetry(sf + gi.vecOff, words, sizeof(words))) {
                                    BOOL anyLiveObjPtr = NO;
                                    for (int wi = 0; wi < 2; ++wi) {
                                        uint64_t w = words[wi] & 0x0000ffffffffffffULL;
                                        if (w >= 0x100000000ULL && w < 0x0000800000000000ULL) {
                                            uint64_t kp = 0;
                                            if (FFProcReadU64Retry(w, &kp)) {
                                                kp &= 0x0000ffffffffffffULL;
                                                if (kp >= 0x100000000ULL && kp < 0x0000800000000000ULL) {
                                                    anyLiveObjPtr = YES;
                                                    break;
                                                }
                                            }
                                        }
                                    }
                                    if (!anyLiveObjPtr) {
                                        ioOffsets->silentGadgetFn = fn;
                                        ioOffsets->silentGadgetMode = gi.mode;
                                        ioOffsets->silentGadgetPtrOff = gi.ptrOff;
                                        ioOffsets->silentGadgetVecOff = gi.vecOff;
                                        ioOffsets->silentGadgetStaticTiRVA = gi.staticTiRVA;
                                        FFLog(logger, @"[SilentProbe] FAST %s voff=%#x orig=%#llx -> gadget=%#llx mode=3 vec=%#x tiRVA=%#llx",
                                              getters[si], ioOffsets->weaponAimVtableOffset,
                                              ioOffsets->weaponOrigAimFn, fn, gi.vecOff, gi.staticTiRVA);
                                        return;
                                    }
                                }
                            }
                        }
                    } else if (fastDbgInsn == 0 && failInsn != 0) {
                        fastDbgInsn = failInsn;
                        fastDbgIdx = failIdx;
                    }
                }
            }
        }
    }

    static uint64_t sVec4LastUFBase = 0;
    static uint32_t sVec4AttemptsForUF = 0;
    static double sVec4LastScanTime = 0.0;
    if (sVec4LastUFBase != mr->ufBase) {
        sVec4LastUFBase = mr->ufBase;
        sVec4AttemptsForUF = 0;
        sVec4LastScanTime = 0.0;
    }
    double nowSec = [NSDate date].timeIntervalSince1970;
    double cooldownSec = (sVec4AttemptsForUF < 4U) ? 3.5 : 10.0;
    if (sVec4AttemptsForUF > 0 && (nowSec - sVec4LastScanTime) < cooldownSec) {
        FFProbeResidentGadgetsViaImgs(mr, isPatchedFn, resModPtrs, resModCnts, resModCore, resModN, ioOffsets, logger);
        return;
    }
    if (sVec4AttemptsForUF < 100U) sVec4AttemptsForUF++;
    sVec4LastScanTime = nowSec;

    uint8_t *retCache = calloc(1, typeCap); // 0=unknown, 1=non-4F, 2=4F HFA
    if (!retCache) return;

    uint32_t wpnCheckTids[14] = {weaponTid, bmpiTid, jkcdTid, cbepTid, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX};
    int wpnTidCnt = 4;
    uint32_t aiamTid = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "AIAMHLHALBL");
    uint32_t fkhkTid = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "FKHKILGCKEJ");
    uint32_t kaolTid = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "KAOLADGABLG");
    uint32_t jacTid  = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "JACJIOEPELH");
    uint32_t ilgTid  = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "ILGOMFHNHAE");
    if (aiamTid != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = aiamTid;
    if (fkhkTid != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = fkhkTid;
    if (kaolTid != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = kaolTid;
    if (jacTid  != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = jacTid;
    if (ilgTid  != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = ilgTid;
    // Include base classes of weaponTid (up to 3 hops, before Object/MonoBehaviour) for inherited getters
    uint32_t parentWalk = weaponTid;
    for (int hop = 0; hop < 3 && parentWalk != UINT32_MAX && wpnTidCnt < 14; ++hop) {
        uint32_t pu[24] = {0};
        if (!FFReadTypeDef(ctx, parentWalk, pu) || pu[4] == 0xffffffffU) break;
        uint32_t pTid = FFResolveTypeDefIndexFromIl2CppType(ctx, pu[4]);
        if (pTid == UINT32_MAX || pTid >= ctx->tdCount) break;
        uint32_t ptu[24] = {0};
        if (!FFReadTypeDef(ctx, pTid, ptu)) break;
        char pnm[64] = {0};
        const char *pn = FFMetaCStr(ctx, ptu[0], pnm, sizeof(pnm));
        if (strcmp(pn, "Object") == 0 || strcmp(pn, "MonoBehaviour") == 0 || strcmp(pn, "Component") == 0) break;
        BOOL seenP = NO;
        for (int ti = 0; ti < wpnTidCnt; ++ti) if (wpnCheckTids[ti] == pTid) { seenP = YES; break; }
        if (!seenP) wpnCheckTids[wpnTidCnt++] = pTid;
        parentWalk = pTid;
    }

    uint32_t llkbSafeMaxEnd = 0x740U;
    if (weaponTid != UINT32_MAX && weaponTid < ctx->tdCount) {
        uint32_t wu[24] = {0};
        if (FFReadTypeDef(ctx, weaponTid, wu)) {
            uint32_t wfStart = wu[8], wfCnt = wu[17] & 0xffffU;
            uint64_t wfoArr = 0;
            if (wfStart != 0xffffffffU && wfCnt > 0 &&
                FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)weaponTid * 8ULL, &wfoArr) && wfoArr) {
                uint32_t maxOff = 0;
                for (uint32_t k = 0; k < wfCnt; ++k) {
                    uint32_t foff = 0;
                    if (FFProcReadU32Retry(wfoArr + (uint64_t)k * 4ULL, &foff) && foff >= 0x10U && foff < 0x1000U) {
                        if (foff > maxOff) maxOff = foff;
                    }
                }
                if (maxOff >= 0x500U && maxOff <= 0x900U) llkbSafeMaxEnd = maxOff;
            }
        }
    }

    uint64_t bestNoIFix[3] = {0, 0, 0};
    FFVec4GadgetInfo bestInfoNoIFix[3] = {0};
    int bestScoreNoIFix1 = -1;

    uint64_t bestIFix[3] = {0, 0, 0};
    FFVec4GadgetInfo bestInfoIFix[3] = {0};
    int bestScoreIFix1 = -1;

    int dbg4FCnt = 0, dbgDecCnt = 0, dbgRej1 = 0, dbgRej2 = 0, dbgRej3 = 0;
    int dbgIfixTot = 0, dbgIfixM1 = 0, dbgIfixM2 = 0, dbgIfixM3 = 0;
    uint32_t dbgSampleFailInsn = 0;
    int dbgSampleFailIdx = -1;
    uint64_t dbgSampleRej1Tid = 0;
    uint32_t dbgSampleRej1Off = 0;
    uint32_t dbgMaxRej1Off = 0;

    for (int imIdx = 0; imIdx < imgCnt; ++imIdx) {
        const FFCodeGenImg *img = &imgs[imIdx];
        for (uint32_t tid = img->typeStart; tid < img->typeEnd; ++tid) {
            uint32_t u[24] = {0};
            if (!FFReadTypeDef(ctx, tid, u)) {
                if (ctx->tdCache && ctx->tdStartVA != 0 && ctx->tdStride > 0) {
                    uint64_t va = ctx->tdStartVA + (uint64_t)tid * (uint64_t)ctx->tdStride;
                    uint32_t p0 = (uint32_t)((va - ctx->tdPageBase) >> 14);
                    uint32_t p1 = (uint32_t)(((va + ctx->tdStride - 1ULL) - ctx->tdPageBase) >> 14);
                    if (p0 == p1 && p0 < ctx->tdPageCount && ctx->tdPageState[p0] == 2) {
                        uint64_t nextPageVA = ctx->tdPageBase + ((uint64_t)p0 + 1ULL) * 0x4000ULL;
                        if (nextPageVA > ctx->tdStartVA) {
                            uint32_t nextIdx = (uint32_t)((nextPageVA - ctx->tdStartVA) / (uint64_t)ctx->tdStride);
                            if (nextIdx > tid + 1U) tid = nextIdx - 1U;
                        }
                    }
                }
                continue;
            }
            uint32_t mStart = u[9], mCnt = u[16] & 0xffffU;
            if (mStart == 0xffffffffU || mCnt == 0) continue;

            for (uint32_t k = 0; k < mCnt; ++k) {
                uint32_t m[10] = {0};
                if (!FFReadMethodDef(ctx, mStart + k, m)) break;
                uint32_t pcnt = (m[9] >> 16) & 0xffU;
                uint32_t retType = m[2]; // Il2CppMethodDefinition.returnType is m[2]
                if (pcnt != 0 || retType >= typeCap) continue;
                BOOL isStatic = (m[8] & 0x0010U) != 0;
                uint32_t rid = m[7] & 0xffffffU;
                if (rid < 1 || rid > img->methodCount) continue;

                uint8_t rc = retCache[retType];
                if (rc == 0) {
                    uint32_t tt = 0, subTid = UINT32_MAX;
                    BOOL is4F = (FFReadIl2CppTypeInfo(ctx, retType, &tt, &subTid) && tt == 0x11U && subTid != UINT32_MAX &&
                                 (subTid == quatTid || subTid == vec4Tid || subTid == colorTid || subTid == rectTid ||
                                  subTid == planeTid || subTid == f4Tid || subTid == mqTid ||
                                  subTid == snv4Tid || subTid == snqTid));
                    rc = is4F ? 2 : 1;
                    retCache[retType] = rc;
                }
                if (rc != 2) continue;
                dbg4FCnt++;

                uint64_t fn = 0;
                if (!FFProcReadU64Retry(img->methodPtrs + (uint64_t)(rid - 1) * 8ULL, &fn)) continue;
                if (fn > 0 && fn < 0x10000000ULL) fn += mr->ufBase;
                if (fn < mr->textStart || fn >= mr->textEnd) continue;

                FFVec4GadgetInfo gi = {0};
                uint32_t failInsn = 0;
                int failIdx = -1;
                uint64_t passHintTi = (tid == vec4Tid) ? hintTiRVAs[0] : ((tid == colorTid) ? hintTiRVAs[1] : 0);
                uint64_t passHintCls = (tid == vec4Tid) ? hintClsPtrs[0] : ((tid == colorTid) ? hintClsPtrs[1] : 0);
                if (!FFTryDecodeVec4GetterGadgetEx(fn, mr, isPatchedFn, passHintTi, passHintCls,
                                                  &failInsn, &failIdx, &gi)) {
                    if (dbgSampleFailInsn == 0 && failInsn != 0) {
                        dbgSampleFailInsn = failInsn;
                        dbgSampleFailIdx = failIdx;
                    }
                    continue;
                }
                dbgDecCnt++;
                if (isStatic && gi.mode != 3) continue;
                if (gi.usedIFix) {
                    dbgIfixTot++;
                    if (gi.mode == 1) dbgIfixM1++;
                    else if (gi.mode == 2) dbgIfixM2++;
                    else if (gi.mode == 3) dbgIfixM3++;
                    int ifixStat = FFCheckIFixMethodUnpatched(isPatchedFn, mr, gi.ifixId, gi.hasIfixId, logger);
                    if (ifixStat < 0) continue; // hotfix-patched method -> never use
                    // Require verified unpatched (ifixStat == 1) for instance modes; allow mode 3 unless proven patched
                    if (gi.mode != 3 && ifixStat != 1) continue;
                }

                if (gi.mode == 1) {
                    // Pure leaf `ldr [x0 + vecOff]` does not inspect `this` klass; require guaranteed unmapped gap inside LLKBKJNHFAO base allocation!
                    int score = 0;
                    if (FFIsTypeRangePureScalarOrGap(ctx, wpnCheckTids, wpnTidCnt, gi.vecOff, 16, llkbSafeMaxEnd, ioOffsets, &score) &&
                        score >= 110) {
                        if (!gi.usedIFix && score > bestScoreNoIFix1) {
                            bestScoreNoIFix1 = score;
                            bestNoIFix[0] = fn;
                            bestInfoNoIFix[0] = gi;
                        } else if (gi.usedIFix && score > bestScoreIFix1) {
                            bestScoreIFix1 = score;
                            bestIFix[0] = fn;
                            bestInfoIFix[0] = gi;
                        }
                    } else {
                        dbgRej1++;
                        if (gi.vecOff > dbgMaxRej1Off) dbgMaxRej1Off = gi.vecOff;
                        if (dbgSampleRej1Tid == 0) {
                            dbgSampleRej1Tid = tid;
                            dbgSampleRej1Off = gi.vecOff;
                        }
                    }
                } else if (gi.mode == 2 && (bestNoIFix[1] == 0 || bestIFix[1] == 0)) {
                    BOOL accepted2 = NO;
                    // Verify ptrOff is a managed object field on LLKBKJNHFAO (exclude Player/MMEK/State/GunFeel/SubStat/HitInfo)
                    if (gi.ptrOff >= 0x98U && gi.ptrOff < 0x840U &&
                        gi.ptrOff != ioOffsets->weaponMmekOffset &&
                        gi.ptrOff != ioOffsets->weaponStateObjOffset &&
                        gi.ptrOff != ioOffsets->weaponGunFeelOffset &&
                        gi.ptrOff != ioOffsets->weaponSubStatOffset &&
                        gi.ptrOff != ioOffsets->weaponHitInfoOffset &&
                        gi.vecOff >= 0x10U && gi.vecOff <= 0x400U) {
                        uint32_t objTid = weaponTid;
                        uint32_t foundSubTid = UINT32_MAX;
                        for (int hop = 0; hop < 3 && objTid != UINT32_MAX; ++hop) {
                            uint32_t ou[24] = {0};
                            if (!FFReadTypeDef(ctx, objTid, ou)) break;
                            uint32_t fStart = ou[8], fCnt = ou[17] & 0xffffU;
                            uint64_t foArr = 0;
                            if (fStart != 0xffffffffU && fCnt > 0 &&
                                FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)objTid * 8ULL, &foArr) && foArr) {
                                for (uint32_t fk = 0; fk < fCnt; ++fk) {
                                    uint32_t f[3] = {0};
                                    if (!FFReadFieldDef(ctx, fStart + fk, f)) break;
                                    uint32_t foff = 0;
                                    if (FFProcReadU32Retry(foArr + (uint64_t)fk * 4ULL, &foff) && foff == gi.ptrOff) {
                                        uint32_t ptt = 0;
                                        if (FFReadIl2CppTypeInfo(ctx, f[1], &ptt, &foundSubTid) && ptt == 0x12U) break;
                                        foundSubTid = UINT32_MAX;
                                    }
                                }
                            }
                            if (foundSubTid != UINT32_MAX) break;
                            objTid = (ou[4] != 0xffffffffU) ? FFResolveTypeDefIndexFromIl2CppType(ctx, ou[4]) : UINT32_MAX;
                        }
                        if (foundSubTid != UINT32_MAX) {
                            // Verify sub-object [vecOff .. +16) contains no pointers
                            BOOL subOk = YES;
                            uint32_t su[24] = {0};
                            uint64_t sfoArr = 0;
                            if (FFReadTypeDef(ctx, foundSubTid, su)) {
                                uint32_t sfStart = su[8], sfCnt = su[17] & 0xffffU;
                                if (sfStart != 0xffffffffU && sfCnt > 0 &&
                                    FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)foundSubTid * 8ULL, &sfoArr) && sfoArr) {
                                    for (uint32_t sfk = 0; sfk < sfCnt; ++sfk) {
                                        uint32_t sf[3] = {0};
                                        if (!FFReadFieldDef(ctx, sfStart + sfk, sf)) break;
                                        uint32_t sfoff = 0;
                                        if (!FFProcReadU32Retry(sfoArr + (uint64_t)sfk * 4ULL, &sfoff)) continue;
                                        uint32_t stt = 0;
                                        if (FFReadIl2CppTypeInfo(ctx, sf[1], &stt, NULL)) {
                                            if (sfoff < gi.vecOff + 16U && sfoff + 8U > gi.vecOff &&
                                                !(stt == 2 || stt == 8 || stt == 9 || stt == 12)) {
                                                subOk = NO; break;
                                            }
                                        }
                                    }
                                }
                            }
                            if (subOk) {
                                accepted2 = YES;
                                if (!gi.usedIFix && bestNoIFix[1] == 0) {
                                    bestNoIFix[1] = fn;
                                    bestInfoNoIFix[1] = gi;
                                } else if (gi.usedIFix && bestIFix[1] == 0) {
                                    bestIFix[1] = fn;
                                    bestInfoIFix[1] = gi;
                                }
                            }
                        }
                    }
                    if (!accepted2) dbgRej2++;
                } else if (gi.mode == 3 && ((!gi.usedIFix && bestNoIFix[2] == 0) || (gi.usedIFix && bestIFix[2] == 0))) {
                    char nsBuf[96] = {0}, clBuf[96] = {0}, mnBuf[96] = {0};
                    const char *tns = FFMetaCStr(ctx, u[1], nsBuf, sizeof(nsBuf));
                    const char *tnm = FFMetaCStr(ctx, u[0], clBuf, sizeof(clBuf));
                    const char *mnm = FFMetaCStr(ctx, m[0], mnBuf, sizeof(mnBuf));
                    BOOL safeUnityInfColor = (strcmp(tns, "UnityEngine") == 0 &&
                        ((strcmp(tnm, "Vector4") == 0 && (strcmp(mnm, "get_negativeInfinity") == 0 || strcmp(mnm, "get_positiveInfinity") == 0)) ||
                         (strcmp(tnm, "Color") == 0 && (strcmp(mnm, "get_magenta") == 0 || strcmp(mnm, "get_cyan") == 0 || strcmp(mnm, "get_gray") == 0 || strcmp(mnm, "get_grey") == 0))));
                    BOOL badGetterName = (strcmp(mnm, "get_zero") == 0 || strcmp(mnm, "get_one") == 0 ||
                                          strcmp(mnm, "get_white") == 0 || strcmp(mnm, "get_black") == 0 ||
                                          strcmp(mnm, "get_clear") == 0 || strcmp(mnm, "get_identity") == 0);
                    BOOL nameOk = safeUnityInfColor ||
                        (!badGetterName &&
                         strcmp(tnm, "GameVarDef") != 0 &&
                         strcmp(tnm, "Bounds") != 0 && strcmp(tnm, "Matrix4x4") != 0);
                    BOOL liveOk = NO;
                    if (nameOk && gi.staticTiRVA) {
                        uint64_t clsPtr = 0;
                        uint32_t cctor = 0;
                        uint64_t sf = 0;
                        uint64_t words[2] = {0, 0};
                        if (FFProcReadU64Retry(mr->ufBase + gi.staticTiRVA, &clsPtr)) {
                            clsPtr &= 0x0000ffffffffffffULL;
                            if (clsPtr >= 0x100000000ULL && clsPtr < 0x0000800000000000ULL &&
                                FFProcReadU32Retry(clsPtr + 0xe0U, &cctor) && cctor != 0 &&
                                FFProcReadU64Retry(clsPtr + 0xb8U, &sf)) {
                                sf &= 0x0000ffffffffffffULL;
                                if (sf >= 0x100000000ULL && sf < 0x0000800000000000ULL &&
                                    FFProcMemReadRetry(sf + gi.vecOff, words, sizeof(words))) {
                                    BOOL anyLiveObjPtr = NO;
                                    for (int wi = 0; wi < 2; ++wi) {
                                        uint64_t w = words[wi] & 0x0000ffffffffffffULL;
                                        if (w >= 0x100000000ULL && w < 0x0000800000000000ULL) {
                                            uint64_t kp = 0;
                                            if (FFProcReadU64Retry(w, &kp)) {
                                                kp &= 0x0000ffffffffffffULL;
                                                if (kp >= 0x100000000ULL && kp < 0x0000800000000000ULL) {
                                                    anyLiveObjPtr = YES;
                                                    break;
                                                }
                                            }
                                        }
                                    }
                                    float f32[4];
                                    uint32_t u32[4];
                                    memcpy(f32, words, sizeof(f32));
                                    memcpy(u32, words, sizeof(u32));
                                    BOOL isSentinelVals =
                                        (f32[0] == 0.0f && f32[1] == 0.0f && f32[2] == 0.0f && f32[3] == 0.0f) ||
                                        (f32[0] == 1.0f && f32[1] == 1.0f && f32[2] == 1.0f && f32[3] == 1.0f) ||
                                        (f32[0] == 0.0f && f32[1] == 0.0f && f32[2] == 0.0f && f32[3] == 1.0f);
                                    BOOL floatBitsOK = safeUnityInfColor;
                                    if (!floatBitsOK && !isSentinelVals) {
                                        floatBitsOK = YES;
                                        for (int fi = 0; fi < 4; ++fi) {
                                            uint32_t ab = u32[fi] & 0x7fffffffU;
                                            if (ab != 0U && (ab < 0x38800000U || ab > 0x461c4000U)) {
                                                floatBitsOK = NO;
                                                break;
                                            }
                                        }
                                    }
                                    BOOL metaOk = (!anyLiveObjPtr && !isSentinelVals && floatBitsOK);
                                    if (metaOk) {
                                        uint32_t sfStart = u[8], sfCnt = u[17] & 0xffffU;
                                        uint64_t sfoArr = 0;
                                        if (sfStart != 0xffffffffU && sfCnt > 0 &&
                                            FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)tid * 8ULL, &sfoArr) && sfoArr) {
                                            for (uint32_t sfk = 0; sfk < sfCnt; ++sfk) {
                                                uint32_t sfd[3] = {0};
                                                if (!FFReadFieldDef(ctx, sfStart + sfk, sfd)) break;
                                                if (sfd[1] >= typeCap || !ctx->typesTable) continue;
                                                uint64_t stp = 0;
                                                struct __attribute__((packed)) { uint64_t dv; uint32_t attrs; } stData = {0, 0};
                                                if (!FFProcReadU64Retry(ctx->typesTable + (uint64_t)sfd[1] * 8ULL, &stp)) continue;
                                                stp &= 0x0000ffffffffffffULL;
                                                if (stp < 0x100000000ULL || stp >= 0x0000800000000000ULL ||
                                                    !FFProcMemReadRetry(stp, &stData, sizeof(stData))) continue;
                                                uint32_t stt = 0, sSubTid = UINT32_MAX;
                                                if (!FFReadIl2CppTypePtrInfo(ctx, stp, &stt, &sSubTid)) continue;
                                                // Only non-literal static fields live in static_fields (FIELD_ATTRIBUTE_STATIC=0x10, LITERAL=0x40)
                                                if ((stData.attrs & 0x50U) != 0x10U) continue;
                                                uint32_t sfoff = 0;
                                                if (!FFProcReadU32Retry(sfoArr + (uint64_t)sfk * 4ULL, &sfoff)) continue;
                                                if (sfoff < gi.vecOff + 16U && sfoff + 8U > gi.vecOff) {
                                                    BOOL scalarField = (stt == 2 || stt == 4 || stt == 5 || stt == 6 || stt == 7 || stt == 8 || stt == 9 || stt == 12);
                                                    BOOL vec4Struct = (stt == 0x11U && sSubTid != UINT32_MAX &&
                                                                       (sSubTid == quatTid || sSubTid == vec4Tid || sSubTid == colorTid || sSubTid == rectTid ||
                                                                        sSubTid == planeTid || sSubTid == f4Tid || sSubTid == mqTid ||
                                                                        sSubTid == snv4Tid || sSubTid == snqTid));
                                                    if (!scalarField && !vec4Struct) {
                                                        metaOk = NO;
                                                        break;
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    liveOk = metaOk;
                                }
                            }
                        }
                    }
                    if (liveOk) {
                        if (!gi.usedIFix && bestNoIFix[2] == 0) {
                            bestNoIFix[2] = fn;
                            bestInfoNoIFix[2] = gi;
                        } else if (gi.usedIFix && bestIFix[2] == 0) {
                            bestIFix[2] = fn;
                            bestInfoIFix[2] = gi;
                        }
                    } else {
                        dbgRej3++;
                    }
                }
            }
            if (bestNoIFix[2] != 0) break;
        }
        if (bestNoIFix[2] != 0) break;
    }

    free(retCache);

    uint64_t pickedFn = 0;
    FFVec4GadgetInfo pickedInfo = {0};
    // Priority: Non-IFix Mode 3 > Non-IFix Mode 1 (gap) > Non-IFix Mode 2 > Verified-Unpatched IFix Mode 3 > IFix Mode 1 (gap) > IFix Mode 2
    if (bestNoIFix[2] != 0) {
        pickedFn = bestNoIFix[2]; pickedInfo = bestInfoNoIFix[2];
    } else if (bestNoIFix[0] != 0 && bestScoreNoIFix1 >= 110) {
        pickedFn = bestNoIFix[0]; pickedInfo = bestInfoNoIFix[0];
    } else if (bestNoIFix[1] != 0) {
        pickedFn = bestNoIFix[1]; pickedInfo = bestInfoNoIFix[1];
    } else if (bestIFix[2] != 0) {
        pickedFn = bestIFix[2]; pickedInfo = bestInfoIFix[2];
    } else if (bestIFix[0] != 0 && bestScoreIFix1 >= 110) {
        pickedFn = bestIFix[0]; pickedInfo = bestInfoIFix[0];
    } else if (bestIFix[1] != 0) {
        pickedFn = bestIFix[1]; pickedInfo = bestInfoIFix[1];
    }
    if (pickedFn) {
        ioOffsets->silentGadgetFn = pickedFn;
        ioOffsets->silentGadgetMode = pickedInfo.mode;
        ioOffsets->silentGadgetPtrOff = pickedInfo.ptrOff;
        ioOffsets->silentGadgetVecOff = pickedInfo.vecOff;
        ioOffsets->silentGadgetStaticTiRVA = pickedInfo.staticTiRVA;
        char clsNm[48] = "";
        if (pickedInfo.mode == 3 && pickedInfo.staticTiRVA != 0) {
            uint64_t cp = 0, np = 0;
            if (FFProcReadU64Retry(mr->ufBase + pickedInfo.staticTiRVA, &cp)) {
                cp &= 0x0000ffffffffffffULL;
                if (cp >= 0x100000000ULL && cp < 0x0000800000000000ULL &&
                    FFProcReadU64Retry(cp + 0x10U, &np)) {
                    np &= 0x0000ffffffffffffULL;
                    if (np >= 0x100000000ULL && np < 0x0000800000000000ULL) {
                        FFProcMemRead(np, clsNm, sizeof(clsNm) - 1U);
                        clsNm[sizeof(clsNm) - 1U] = '\0';
                    }
                }
            }
        }
        FFLog(logger, @"[SilentProbe] voff=%#x orig=%#llx -> gadget=%#llx mode=%u ptr=%#x vec=%#x tiRVA=%#llx cls=%s ifix=%d id=%u",
              ioOffsets->weaponAimVtableOffset,
              ioOffsets->weaponOrigAimFn,
              ioOffsets->silentGadgetFn,
              (unsigned)ioOffsets->silentGadgetMode,
              ioOffsets->silentGadgetPtrOff,
              ioOffsets->silentGadgetVecOff,
              ioOffsets->silentGadgetStaticTiRVA,
              clsNm[0] ? clsNm : "-",
              pickedInfo.usedIFix ? 1 : 0,
              pickedInfo.ifixId);
    } else {
        FFProbeResidentGadgetsViaImgs(mr, isPatchedFn, resModPtrs, resModCnts, resModCore, resModN, ioOffsets, logger);
        if (ioOffsets->silentGadgetFn == 0) {
            FFLog(logger, @"[SilentProbe-Dbg] imgs=%d cg=%u fast=(%d/%d/%d) 4f=%d dec=%d ifix=(%d:%d/%d/%d) rej=(%d/%d/%d) f=%d:%#x d=%d:%#x r1=%llu:%#x..%#x isPatched=%#llx",
                  imgCnt, ctx->cgModuleCount, fastImgHits, fastFnHits, fastDecHits, dbg4FCnt, dbgDecCnt,
                  dbgIfixTot, dbgIfixM1, dbgIfixM2, dbgIfixM3,
                  dbgRej1, dbgRej2, dbgRej3,
                  fastDbgIdx, fastDbgInsn, dbgSampleFailIdx, dbgSampleFailInsn,
                  (unsigned long long)dbgSampleRej1Tid, dbgSampleRej1Off, dbgMaxRej1Off, isPatchedFn);
        }
    }
    if (ioOffsets->zeroFloatGadgetFn == 0) {
        FFProbeResidentGadgetsViaImgs(mr, isPatchedFn, resModPtrs, resModCnts, resModCore, resModN, ioOffsets, logger);
    }
}

static uint64_t FFFindACMethodAddr(const FFIL2CPPContext *ctx,
                                   uint64_t ufBase,
                                   uint32_t tid,
                                   const char *methodName,
                                   int expectedArgc) {
    if (!ctx || !ctx->assemblyCSharpMethodPtrs || !methodName) return 0;
    uint32_t curTid = tid;
    char mnBuf[160] = {0};
    for (int depth = 0; depth < 6 && curTid < ctx->tdCount; ++depth) {
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, curTid, u)) return 0;
        uint32_t mStart = u[9];
        uint32_t mCnt = u[16] & 0xffffU;
        if (mStart != 0xffffffffU && mCnt > 0) {
            for (uint32_t k = 0; k < mCnt; ++k) {
                uint32_t m[10] = {0};
                if (!FFReadMethodDef(ctx, mStart + k, m)) break;
                int pcnt = (int)((m[9] >> 16) & 0xffU);
                if (expectedArgc >= 0 && pcnt != expectedArgc) continue;
                const char *mn = FFMetaCStr(ctx, m[0], mnBuf, sizeof(mnBuf));
                if (strcmp(mn, methodName) == 0) {
                    uint32_t rid = m[7] & 0xffffffU;
                    if (rid >= 1 && rid <= ctx->assemblyCSharpMethodCount) {
                        uint64_t ptr = 0;
                        if (FFProcReadU64Retry(ctx->assemblyCSharpMethodPtrs + (uint64_t)(rid - 1) * 8ULL, &ptr)) {
                            if (ptr >= ufBase) return ptr;
                            if (ptr > 0 && ptr < 0x10000000ULL) return ufBase + ptr;
                        }
                    }
                }
            }
        }
        uint32_t nextTid = FFResolveTypeDefIndexFromIl2CppType(ctx, u[4]);
        if (nextTid == UINT32_MAX || nextTid == curTid) break;
        curTid = nextTid;
    }
    return 0;
}

static void FFAddUniqueTuningOff(uint32_t *arr, uint32_t *ioCnt, uint32_t val) {
    if (val < 0x10 || val >= 0x4000 || !ioCnt || *ioCnt >= FF_MAX_TUNING_OFFSETS) return;
    for (uint32_t i = 0; i < *ioCnt; ++i) {
        if (arr[i] == val) return;
    }
    arr[(*ioCnt)++] = val;
}

static uint32_t FFFindFieldOffsetByType(const FFIL2CPPContext *ctx,
                                        uint32_t tid,
                                        uint32_t targetTid,
                                        uint32_t minOff,
                                        uint32_t maxOff,
                                        int occurrence) {
    if (!ctx || tid >= ctx->tdCount || targetTid == UINT32_MAX) return UINT32_MAX;
    int seen = 0;
    uint32_t curTid = tid;
    for (int hop = 0; hop < 6 && curTid < ctx->tdCount; ++hop) {
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, curTid, u)) break;
        uint32_t fStart = u[8];
        uint32_t fCnt = u[17] & 0xffffU;
        uint64_t foArr = 0;
        if (fStart != 0xffffffffU && fCnt > 0 &&
            FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)curTid * 8ULL, &foArr) && foArr) {
            for (uint32_t k = 0; k < fCnt; ++k) {
                uint32_t f[3] = {0};
                if (!FFReadFieldDef(ctx, fStart + k, f)) break;
                uint32_t foff = 0;
                if (!FFProcReadU32Retry(foArr + (uint64_t)k * 4ULL, &foff)) continue;
                if (foff < minOff || foff > maxOff) continue;
                uint32_t tt = 0, subTid = UINT32_MAX;
                if (FFReadIl2CppTypeInfo(ctx, f[1], &tt, &subTid) && subTid == targetTid) {
                    if (seen == occurrence) return foff;
                    seen++;
                }
            }
        }
        uint32_t parentTypeIdx = u[4];
        if (parentTypeIdx == 0xffffffffU) break;
        curTid = FFResolveTypeDefIndexFromIl2CppType(ctx, parentTypeIdx);
    }
    return UINT32_MAX;
}

static BOOL FFIsTypeFieldWithTType(const FFIL2CPPContext *ctx,
                                   uint32_t tid,
                                   uint32_t targetOff,
                                   uint32_t wantTType) {
    if (!ctx || targetOff < 0x10) return NO;
    uint32_t curTid = tid;
    for (int hop = 0; hop < 6 && curTid < ctx->tdCount; ++hop) {
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, curTid, u)) break;
        uint32_t fStart = u[8];
        uint32_t fCnt = u[17] & 0xffffU;
        uint64_t foArr = 0;
        if (fStart != 0xffffffffU && fCnt > 0 &&
            FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)curTid * 8ULL, &foArr) && foArr) {
            for (uint32_t k = 0; k < fCnt; ++k) {
                uint32_t f[3] = {0};
                if (!FFReadFieldDef(ctx, fStart + k, f)) break;
                uint32_t foff = 0;
                if (!FFProcReadU32Retry(foArr + (uint64_t)k * 4ULL, &foff)) continue;
                if (foff == targetOff) {
                    uint32_t tt = 0;
                    if (FFReadIl2CppTypeInfo(ctx, f[1], &tt, NULL) && tt == wantTType) return YES;
                }
            }
        }
        uint32_t parentTypeIdx = u[4];
        if (parentTypeIdx == 0xffffffffU) break;
        curTid = FFResolveTypeDefIndexFromIl2CppType(ctx, parentTypeIdx);
    }
    return NO;
}

static void FFScanMatchingTuningFieldsAndMethods(const FFIL2CPPContext *ctx,
                                                 uint64_t ufBase,
                                                 uint32_t tid,
                                                 const char *const *needles,
                                                 int needleCount,
                                                 const char *const *excludeNeedles,
                                                 int excludeCount,
                                                 BOOL expandVectors,
                                                 uint32_t *outOffs,
                                                 uint32_t *ioCnt) {
    if (!ctx || tid >= ctx->tdCount || !outOffs || !ioCnt) return;
    uint32_t curTid = tid;
    for (int hop = 0; hop < 4 && curTid < ctx->tdCount; ++hop) {
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, curTid, u)) break;
        uint32_t fStart = u[8], fCnt = u[17] & 0xffffU;
        uint64_t foArr = 0;
        if (fStart != 0xffffffffU && fCnt > 0 &&
            FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)curTid * 8ULL, &foArr) && foArr) {
            for (uint32_t k = 0; k < fCnt; ++k) {
                uint32_t f[3] = {0};
                if (!FFReadFieldDef(ctx, fStart + k, f)) break;
                uint32_t foff = 0;
                if (!FFProcReadU32Retry(foArr + (uint64_t)k * 4ULL, &foff)) continue;
                if (foff < 0x10 || foff >= 0x4000) continue;
                uint32_t tt = 0, subTid = UINT32_MAX;
                if (!FFReadIl2CppTypeInfo(ctx, f[1], &tt, &subTid)) continue;
                uint32_t vecFloats = 0;
                if (tt == 0x0cU) {
                    vecFloats = 1;
                } else if (expandVectors && tt == 0x11U && subTid != UINT32_MAX) {
                    uint32_t su[24] = {0};
                    if (FFReadTypeDef(ctx, subTid, su)) {
                        char sname[64] = {0};
                        const char *sn = FFMetaCStr(ctx, su[0], sname, sizeof(sname));
                        if (strcmp(sn, "Vector2") == 0) vecFloats = 2;
                        else if (strcmp(sn, "Vector3") == 0) vecFloats = 3;
                    }
                }
                if (vecFloats == 0) continue;
                NSString *fname = FFMetaStr(ctx, f[0]);
                NSString *low = fname.lowercaseString ?: @"";
                BOOL hit = NO;
                for (int n = 0; n < needleCount; ++n) {
                    if ([low containsString:[NSString stringWithUTF8String:needles[n]]]) { hit = YES; break; }
                }
                if (!hit) continue;
                BOOL ex = NO;
                for (int e = 0; e < excludeCount; ++e) {
                    if ([low containsString:[NSString stringWithUTF8String:excludeNeedles[e]]]) { ex = YES; break; }
                }
                if (!ex) {
                    for (uint32_t c = 0; c < vecFloats; ++c) {
                        FFAddUniqueTuningOff(outOffs, ioCnt, foff + c * 4U);
                    }
                }
            }
        }
        uint32_t mStart = u[9], mCnt = u[16] & 0xffffU;
        if (ctx->assemblyCSharpMethodPtrs && mStart != 0xffffffffU) {
            for (uint32_t k = 0; k < mCnt; ++k) {
                uint32_t m[10] = {0};
                if (!FFReadMethodDef(ctx, mStart + k, m)) break;
                NSString *mname = FFMetaStr(ctx, m[0]);
                NSString *low = mname.lowercaseString ?: @"";
                BOOL hit = NO;
                for (int n = 0; n < needleCount; ++n) {
                    if ([low containsString:[NSString stringWithUTF8String:needles[n]]]) { hit = YES; break; }
                }
                if (!hit) continue;
                BOOL ex = NO;
                for (int e = 0; e < excludeCount; ++e) {
                    if ([low containsString:[NSString stringWithUTF8String:excludeNeedles[e]]]) { ex = YES; break; }
                }
                if (ex) continue;
                uint32_t rid = m[7] & 0xffffffU;
                if (rid >= 1 && rid <= ctx->assemblyCSharpMethodCount) {
                    uint64_t ptr = 0;
                    if (!FFProcReadU64Retry(ctx->assemblyCSharpMethodPtrs + (uint64_t)(rid - 1) * 8ULL, &ptr)) continue;
                    if (ptr > 0 && ptr < 0x10000000ULL) ptr += ufBase;
                    if (ptr >= ufBase) {
                        uint32_t cands[8] = {0};
                        int nc = FFExtractMethodFloatOffsetsFollowTail(ptr, cands, 8);
                        for (int c = 0; c < nc; ++c) {
                            if (FFIsTypeFieldWithTType(ctx, tid, cands[c], 0x0cU) ||
                                (curTid != tid && FFIsTypeFieldWithTType(ctx, curTid, cands[c], 0x0cU))) {
                                FFAddUniqueTuningOff(outOffs, ioCnt, cands[c]);
                            }
                        }
                    }
                }
            }
        }
        uint32_t parentTypeIdx = u[4];
        if (parentTypeIdx == 0xffffffffU) break;
        curTid = FFResolveTypeDefIndexFromIl2CppType(ctx, parentTypeIdx);
    }
}

static void FFScanMatchingR4MethodsAndFields(const FFIL2CPPContext *ctx,
                                             uint64_t ufBase,
                                             uint32_t tid,
                                             const char *const *needles,
                                             int needleCount,
                                             const char *const *excludeNeedles,
                                             int excludeCount,
                                             uint32_t *outOffs,
                                             uint32_t *ioCnt) {
    FFScanMatchingTuningFieldsAndMethods(ctx, ufBase, tid, needles, needleCount,
                                         excludeNeedles, excludeCount, NO, outOffs, ioCnt);
}

static BOOL FFIsTypeDefSubclassOf(const FFIL2CPPContext *ctx, uint32_t tid, uint32_t targetBaseTid) {
    if (!ctx || tid >= ctx->tdCount || targetBaseTid >= ctx->tdCount) return NO;
    if (tid == targetBaseTid) return YES;
    uint32_t curTid = tid;
    for (int hop = 0; hop < 8 && curTid < ctx->tdCount; ++hop) {
        if (curTid == targetBaseTid) return YES;
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, curTid, u)) break;
        uint32_t parentTypeIdx = u[4];
        if (parentTypeIdx == 0xffffffffU) break;
        uint32_t nextTid = FFResolveTypeDefIndexFromIl2CppType(ctx, parentTypeIdx);
        if (nextTid == UINT32_MAX || nextTid == curTid) break;
        curTid = nextTid;
    }
    return NO;
}

/// Scans Match class (+ inherited parent chain) for fields of type Player, List<Player>, HashSet<Player>, or Dictionary<*, Player>
static BOOL FFDiscoverMatchPlayerCollections(const FFIL2CPPContext *ctx,
                                             uint32_t matchTid,
                                             uint32_t playerTid,
                                             FFGameOffsets *outOffsets) {
    if (!ctx || matchTid >= ctx->tdCount || playerTid >= ctx->tdCount || !ctx->typesTable || !outOffsets) return NO;

    uint32_t foundLocal = 0;
    uint32_t dictCount = 0;
    uint32_t listCount = 0;
    uint32_t hashCount = 0;
    uint32_t dictOffs[FF_MAX_MATCH_PLAYER_DICTS] = {0};
    uint32_t dictStrides[FF_MAX_MATCH_PLAYER_DICTS] = {0};
    uint32_t dictValOffs[FF_MAX_MATCH_PLAYER_DICTS] = {0};
    uint32_t listOffs[FF_MAX_MATCH_PLAYER_LISTS] = {0};
    uint32_t hashOffs[FF_MAX_MATCH_PLAYER_HASHSETS] = {0};
    uint32_t seenOffs[256] = {0};
    int seenCnt = 0;

    uint32_t curTid = matchTid;
    for (int depth = 0; depth < 6 && curTid != UINT32_MAX && curTid < ctx->tdCount; ++depth) {
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, curTid, u)) break;
        uint32_t fStart = u[8];
        uint32_t fCnt = u[17] & 0xffffU;
        uint64_t foArr = 0;
        if (fStart != 0xffffffffU && fCnt > 0 &&
            FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)curTid * 8ULL, &foArr) && foArr) {
            for (uint32_t k = 0; k < fCnt; ++k) {
                uint32_t f[3] = {0};
                if (!FFReadFieldDef(ctx, fStart + k, f)) break;
                uint32_t off = 0;
                if (!FFProcReadU32Retry(foArr + (uint64_t)k * 4ULL, &off)) continue;
                if (off < 0x10 || off > 0x2000) continue;
                BOOL dupOff = NO;
                for (int si = 0; si < seenCnt; ++si) {
                    if (seenOffs[si] == off) { dupOff = YES; break; }
                }
                if (dupOff) continue;
                if (seenCnt < 256) seenOffs[seenCnt++] = off;

                uint32_t ttype = 0, subTid = UINT32_MAX;
                uint32_t typeCap = (ctx->typesCount > 0) ? ctx->typesCount : 500000U;
                if (f[1] == 0xffffffffU || f[1] >= typeCap) continue;
                uint64_t tp = 0;
                if (!FFProcReadU64Retry(ctx->typesTable + (uint64_t)f[1] * 8ULL, &tp)) continue;
                if (!FFReadIl2CppTypePtrInfo(ctx, tp, &ttype, &subTid)) continue;

                struct __attribute__((packed)) { uint64_t dv; uint32_t attrs; } tData = {0, 0};
                if (!FFProcMemReadRetry(tp & 0x0000ffffffffffffULL, &tData, sizeof(tData))) continue;
                uint64_t dv = tData.dv;

                if ((ttype == 17 || ttype == 18) && subTid != UINT32_MAX &&
                    (subTid == playerTid || FFIsTypeDefSubclassOf(ctx, subTid, playerTid)) &&
                    !foundLocal) {
                    foundLocal = off;
                } else if (ttype == 21 && (dv & (UINT64_C(1) << 55)) == 0) {
                    uint64_t gclsVA = dv & 0x0000ffffffffffffULL;
                    if (gclsVA < 0x100000000ULL || gclsVA >= 0x0000800000000000ULL) continue;
                    // GenericInst -> Il2CppGenericClass { type*, class_inst* }
                    uint64_t gcPair[2] = {0, 0};
                    if (!FFProcMemReadRetry(gclsVA, gcPair, sizeof(gcPair))) continue;
                    uint64_t baseTp = gcPair[0] & 0x0000ffffffffffffULL;
                    uint64_t classInst = gcPair[1] & 0x0000ffffffffffffULL;
                    if (baseTp < 0x100000000ULL || baseTp >= 0x0000800000000000ULL ||
                        classInst < 0x100000000ULL || classInst >= 0x0000800000000000ULL) continue;
                    uint32_t baseTT = 0, baseTid = UINT32_MAX;
                    if (!FFReadIl2CppTypePtrInfo(ctx, baseTp, &baseTT, &baseTid) || baseTid == UINT32_MAX) continue;
                    uint32_t argc = 0;
                    uint64_t argv = 0;
                    if (!FFProcReadU32Retry(classInst, &argc) ||
                        !FFProcReadU64Retry(classInst + 8, &argv)) continue;
                    argv &= 0x0000ffffffffffffULL;
                    if (argc == 0 || argc > 4 || argv < 0x100000000ULL || argv >= 0x0000800000000000ULL) continue;

                    // Check if last generic argument is COW.GamePlay.Player
                    uint64_t argLastTp = 0;
                    if (!FFProcReadU64Retry(argv + (uint64_t)(argc - 1) * 8ULL, &argLastTp)) continue;
                    uint32_t argTT = 0, argTid = UINT32_MAX;
                    if (!FFReadIl2CppTypePtrInfo(ctx, argLastTp, &argTT, &argTid)) continue;
                    if ((argTT == 17 || argTT == 18) && argTid != UINT32_MAX &&
                        (argTid == playerTid || FFIsTypeDefSubclassOf(ctx, argTid, playerTid))) {
                        uint32_t bu[24] = {0};
                        if (FFReadTypeDef(ctx, baseTid, bu)) {
                            NSString *bname = FFMetaStr(ctx, bu[0]);
                            if ([bname hasPrefix:@"Dictionary`2"] && dictCount < FF_MAX_MATCH_PLAYER_DICTS) {
                                uint32_t stride = 0x18;
                                uint32_t valOff = 0x10;
                                if (argc >= 2) {
                                    uint64_t keyTp = 0;
                                    if (FFProcReadU64Retry(argv, &keyTp)) {
                                        uint32_t keyTT = 0, keyTid = UINT32_MAX;
                                        if (FFReadIl2CppTypePtrInfo(ctx, keyTp, &keyTT, &keyTid) &&
                                            keyTT == 17 && keyTid != UINT32_MAX) {
                                            uint32_t ku[24] = {0};
                                            if (FFReadTypeDef(ctx, keyTid, ku)) {
                                                BOOL isEnum = (ku[20] & 2U) != 0;
                                                if (!isEnum) {
                                                    // Non-enum struct key (e.g. HMGPJFPFGNN = 24B -> Entry stride 40B, value +0x20)
                                                    stride = 0x28;
                                                    valOff = 0x20;
                                                }
                                            }
                                        }
                                    }
                                }
                                dictOffs[dictCount] = off;
                                dictStrides[dictCount] = stride;
                                dictValOffs[dictCount] = valOff;
                                dictCount++;
                            } else if ([bname hasPrefix:@"List`1"] && listCount < FF_MAX_MATCH_PLAYER_LISTS) {
                                listOffs[listCount++] = off;
                            } else if ([bname hasPrefix:@"HashSet`1"] && hashCount < FF_MAX_MATCH_PLAYER_HASHSETS) {
                                hashOffs[hashCount++] = off;
                            }
                        }
                    }
                }
            }
        }
        if (u[4] == 0xffffffffU) break;
        uint32_t nextTid = FFResolveTypeDefIndexFromIl2CppType(ctx, u[4]);
        if (nextTid == UINT32_MAX || nextTid == curTid) break;
        curTid = nextTid;
    }

    if (foundLocal) outOffsets->matchLocalPlayerOffset = foundLocal;
    if (dictCount > 0) {
        outOffsets->matchPlayerDictCount = dictCount;
        memcpy(outOffsets->matchPlayerDictOffsets, dictOffs, sizeof(dictOffs));
        memcpy(outOffsets->matchPlayerDictEntryStrides, dictStrides, sizeof(dictStrides));
        memcpy(outOffsets->matchPlayerDictValueOffsets, dictValOffs, sizeof(dictValOffs));
    }
    if (listCount > 0) {
        outOffsets->matchPlayerListCount = listCount;
        memcpy(outOffsets->matchPlayerListOffsets, listOffs, sizeof(listOffs));
    }
    if (hashCount > 0) {
        outOffsets->matchPlayerHashSetCount = hashCount;
        memcpy(outOffsets->matchPlayerHashSetOffsets, hashOffs, sizeof(hashOffs));
    }
    return (dictCount > 0 || listCount > 0 || hashCount > 0);
}

#pragma mark - Spread (ODCG / SubStat / Weapon), ReloadScale & GameVarDef Probing

static void FFResolveODCGFields(const FFIL2CPPContext *ctx,
                                const FFMachORanges *mr,
                                uint32_t attrTid,
                                FFGameOffsets *ioOffsets,
                                void (^logger)(NSString *)) {
    if (!ctx || !ioOffsets || attrTid == UINT32_MAX) return;
    uint32_t odcgTid = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "ODCGOPGCDFF");
    if (odcgTid == UINT32_MAX) return;

    // Always populate PlayerAttributes ODCGOPGCDFF fields regardless of inner float offset resolution
    {
        static const char *const kOdcgFields[] = {
            "BuffWeaponScatterScale",
            "BuffEcaWeaponScatterScale",
            "BuffEcaScatterNumScale",
            "BuffEcaScatterMaxScale"
        };
        for (int oi = 0; oi < 4; ++oi) {
            uint32_t tIdx = UINT32_MAX;
            uint32_t fOff = FFFindFieldOffsetInType(ctx, attrTid, kOdcgFields[oi], &tIdx);
            if (fOff >= 0x10U && fOff < 0x1000U && tIdx != UINT32_MAX) {
                uint32_t fTid = FFResolveTypeDefIndexFromIl2CppType(ctx, tIdx);
                if (fTid == odcgTid || FFIsTypeDefSubclassOf(ctx, odcgTid, fTid) || FFIsTypeDefSubclassOf(ctx, fTid, odcgTid)) {
                    BOOL exists = NO;
                    for (uint32_t k = 0; k < ioOffsets->attrScatterObjCount; ++k) {
                        if (ioOffsets->attrScatterObjOffsets[k] == fOff) { exists = YES; break; }
                    }
                    if (!exists && ioOffsets->attrScatterObjCount < 8) {
                        ioOffsets->attrScatterObjOffsets[ioOffsets->attrScatterObjCount++] = fOff;
                    }
                }
            }
        }
    }

    if (ioOffsets->odcgFloatOffset == 0) {
        uint32_t curTid = odcgTid;
        for (int hop = 0; hop < 4 && curTid != UINT32_MAX && curTid < ctx->tdCount; ++hop) {
            uint32_t ou[24] = {0};
            if (!FFReadTypeDef(ctx, curTid, ou)) break;
            uint32_t fStart = ou[8], fCnt = ou[17] & 0xffffU;
            uint64_t foArr = 0;
            if (fStart != 0xffffffffU && fCnt > 0 &&
                FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)curTid * 8ULL, &foArr) && foArr) {
                for (uint32_t ok = 0; ok < fCnt; ++ok) {
                    uint32_t ofd[3] = {0};
                    if (!FFReadFieldDef(ctx, fStart + ok, ofd)) break;
                    uint32_t foff = 0;
                    if (!FFProcReadU32Retry(foArr + (uint64_t)ok * 4ULL, &foff) || foff < 0x10U) continue;
                    uint32_t tt = 0, sTid = UINT32_MAX;
                    if (!FFReadIl2CppTypeInfo(ctx, ofd[1], &tt, &sTid)) continue;
                    if (tt == 0x0cU) {
                        ioOffsets->odcgFloatOffset = foff;
                        break;
                    } else if (tt == 0x11U && sTid != UINT32_MAX && sTid < ctx->tdCount) {
                        uint32_t nu[24] = {0};
                        char nBuf[48] = {0};
                        if (FFReadTypeDef(ctx, sTid, nu)) {
                            const char *sn = FFMetaCStr(ctx, nu[0], nBuf, sizeof(nBuf));
                            if (strncmp(sn, "TssSdt", 6) != 0) {
                                uint32_t nfStart = nu[8], nfCnt = nu[17] & 0xffffU;
                                uint64_t nfoArr = 0;
                                if (nfStart != 0xffffffffU && nfCnt > 0 && nfCnt <= 8U &&
                                    FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)sTid * 8ULL, &nfoArr) && nfoArr) {
                                    for (uint32_t nk = 0; nk < nfCnt; ++nk) {
                                        uint32_t nfd[3] = {0};
                                        if (!FFReadFieldDef(ctx, nfStart + nk, nfd)) break;
                                        uint32_t nfoff = 0, ntt = 0;
                                        if (FFProcReadU32Retry(nfoArr + (uint64_t)nk * 4ULL, &nfoff) &&
                                            FFReadIl2CppTypeInfo(ctx, nfd[1], &ntt, NULL) && ntt == 0x0cU && nfoff < 0x40U) {
                                            uint32_t candOff = (nfoff >= 0x10U) ? (foff + nfoff - 0x10U) : (foff + nfoff);
                                            if (candOff >= 0x10U && candOff < 0x100U) {
                                                ioOffsets->odcgFloatOffset = candOff;
                                                break;
                                            }
                                        }
                                    }
                                    if (ioOffsets->odcgFloatOffset >= 0x10U) break;
                                }
                            }
                        }
                    }
                }
            }
            if (ioOffsets->odcgFloatOffset >= 0x10U) break;

            // Also inspect getter methods on ODCGOPGCDFF / parent class (no 24-method cap)
            if (mr && ctx->assemblyCSharpMethodPtrs) {
                uint32_t mStart = ou[9], mCnt = ou[16] & 0xffffU;
                if (mStart != 0xffffffffU && mCnt > 0) {
                    for (uint32_t mk = 0; mk < mCnt; ++mk) {
                        uint32_t m[10] = {0};
                        if (!FFReadMethodDef(ctx, mStart + mk, m)) break;
                        uint32_t rid = m[7] & 0xffffffU;
                        if (rid < 1 || rid > ctx->assemblyCSharpMethodCount) continue;
                        uint64_t mPtr = 0;
                        if (!FFProcReadU64Retry(ctx->assemblyCSharpMethodPtrs + (uint64_t)(rid - 1) * 8ULL, &mPtr)) continue;
                        if (mPtr > 0 && mPtr < 0x10000000ULL) mPtr += mr->ufBase;
                        if (mPtr < mr->textStart || mPtr >= mr->textEnd) continue;
                        FFFloatHit hits[8];
                        int nh = FFExtractMethodFloatHitsFollowTail(mPtr, hits, 8, YES);
                        for (int hi = 0; hi < nh; ++hi) {
                            if (hits[hi].parentOff == 0 && hits[hi].fieldOff >= 0x10U && hits[hi].fieldOff < 0x100U &&
                                FFIsTypeFieldWithTType(ctx, odcgTid, hits[hi].fieldOff, 0x0cU)) {
                                ioOffsets->odcgFloatOffset = hits[hi].fieldOff;
                                break;
                            }
                        }
                        if (ioOffsets->odcgFloatOffset >= 0x10U) break;
                    }
                }
            }
            if (ioOffsets->odcgFloatOffset >= 0x10U) break;
            if (ou[4] == 0xffffffffU) break;
            curTid = FFResolveTypeDefIndexFromIl2CppType(ctx, ou[4]);
        }
    }

    if (ioOffsets->odcgFloatOffset < 0x10U && logger) {
        static uint32_t sLoggedOdcgTid = UINT32_MAX;
        if (sLoggedOdcgTid != odcgTid) {
            sLoggedOdcgTid = odcgTid;
            NSMutableString *fdesc = [[NSMutableString alloc] init];
            uint32_t ou[24] = {0};
            if (FFReadTypeDef(ctx, odcgTid, ou)) {
                uint32_t pTid = (ou[4] != 0xffffffffU) ? FFResolveTypeDefIndexFromIl2CppType(ctx, ou[4]) : UINT32_MAX;
                uint32_t fStart = ou[8], fCnt = ou[17] & 0xffffU;
                uint64_t foArr = 0;
                if (fStart != 0xffffffffU && fCnt > 0 &&
                    FFProcReadU64Retry(ctx->fieldOffsetsTable + (uint64_t)odcgTid * 8ULL, &foArr) && foArr) {
                    for (uint32_t ok = 0; ok < fCnt && ok < 6U; ++ok) {
                        uint32_t ofd[3] = {0};
                        if (!FFReadFieldDef(ctx, fStart + ok, ofd)) break;
                        uint32_t foff = 0, tt = 0, sTid = UINT32_MAX;
                        FFProcReadU32Retry(foArr + (uint64_t)ok * 4ULL, &foff);
                        FFReadIl2CppTypeInfo(ctx, ofd[1], &tt, &sTid);
                        char snBuf[48] = {0};
                        if (sTid != UINT32_MAX && sTid < ctx->tdCount) {
                            uint32_t su[24] = {0};
                            if (FFReadTypeDef(ctx, sTid, su)) FFMetaCStr(ctx, su[0], snBuf, sizeof(snBuf));
                        }
                        [fdesc appendFormat:@"%s%#x:t%u(%s)", ok ? "," : "", foff, tt, snBuf[0] ? snBuf : "-"];
                    }
                }
                FFLog(logger, @"[ODCGProbe] tid=%u p=%u fields=[%@]", odcgTid, pTid, fdesc);
            }
        }
    }
}

static void FFResolveExtraScatterOffsets(const FFIL2CPPContext *ctx,
                                         const FFMachORanges *mr,
                                         uint32_t attrTid,
                                         uint32_t weaponTid,
                                         uint32_t bmpiTid,
                                         uint32_t jkcdTid,
                                         uint32_t cbepTid,
                                         uint32_t cadeTid,
                                         uint32_t apjfTid,
                                         uint32_t nlhfTid,
                                         uint32_t gunFeelTid,
                                         FFGameOffsets *ioOffsets) {
    if (!ctx || !mr || !ioOffsets) return;

    // 1. Additional PlayerAttributes scatter/accuracy getters
    if (attrTid != UINT32_MAX) {
        static const char *const kAttrScGetters[] = {
            "GetScatterRate",
            "get_SkillScatterRate",
            "get_SkillScatterRateSighting",
            "get_SkillStreetBoyScatterMaxScale",
            "get_WeaponScatterScale",
            "get_ScatterRateScale",
            "get_FSModeFireAccuracy"
        };
        for (int gi = 0; gi < 7; ++gi) {
            uint64_t fn = FFFindACMethodAddr(ctx, mr->ufBase, attrTid, kAttrScGetters[gi], 0);
            if (!fn) continue;
            FFFloatHit hits[16];
            int nh = FFExtractMethodFloatHitsFollowTail(fn, hits, 16, NO);
            for (int hi = 0; hi < nh; ++hi) {
                if (hits[hi].parentOff == 0 && FFIsTypeFieldWithTType(ctx, attrTid, hits[hi].fieldOff, 0x0cU)) {
                    FFAddUniqueTuningOff(ioOffsets->attrScatterOffsets, &ioOffsets->attrScatterCount, hits[hi].fieldOff);
                }
            }
        }
    }

    // 2. Scan SubStat classes (CADEFBGCPFE / APJFAEELCKH / NLHFMKODIGB) for scatter fields & getters too
    static const char *const kSubScNeedles[] = {"scatter", "spread", "accuracy", "deviation", "bloom"};
    static const char *const kSubExNeedles[] = {"recover", "reset", "threshold", "cool", "time", "duration", "lowerbound", "upperbound"};
    const uint32_t subCheckTids[3] = {cadeTid, apjfTid, nlhfTid};
    for (int si = 0; si < 3; ++si) {
        if (subCheckTids[si] != UINT32_MAX) {
            FFScanMatchingR4MethodsAndFields(ctx, mr->ufBase, subCheckTids[si],
                                             kSubScNeedles, 5, kSubExNeedles, 8,
                                             ioOffsets->weaponSubStatScatterOffsets, &ioOffsets->weaponSubStatScatterCount);
        }
    }

    // 3. Extract hits across ALL weapon scatter helper functions (including 1/2-arg methods)
    uint64_t extraFns[20] = {
        ioOffsets->fnWpnScatter,
        ioOffsets->fnWpnScatter2,
        ioOffsets->fnWpnScatter3,
        ioOffsets->fnWpnScatter4,
        ioOffsets->fnBmpiScatter,
        ioOffsets->fnJkcdScatter,
        0
    };
    int fnCnt = 6;
    uint32_t wpnCheckTids[9] = {weaponTid, bmpiTid, jkcdTid, cbepTid, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX};
    int wpnTidCnt = 4;
    uint32_t eAiam = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "AIAMHLHALBL");
    uint32_t eFkhk = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "FKHKILGCKEJ");
    uint32_t eKaol = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "KAOLADGABLG");
    uint32_t eJac  = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "JACJIOEPELH");
    uint32_t eIlg  = FFFindTypeDefAnyNS(ctx, "COW.GamePlay", "", "ILGOMFHNHAE");
    if (eAiam != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = eAiam;
    if (eFkhk != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = eFkhk;
    if (eKaol != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = eKaol;
    if (eJac  != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = eJac;
    if (eIlg  != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = eIlg;
    static const struct { const char *name; int argc; } kExtraScNames[] = {
        {"KGLCPMPEILO", 0}, {"IKMJNIOMNGF", 2}, {"IAAJBIOHJBG", 1},
        {"LOEJLCIIFJO", 0}, {"DILEHKKFPGK", -1}, {"IJIFKKGDCCE", -1}
    };
    for (int ti = 0; ti < wpnTidCnt && fnCnt < 20; ++ti) {
        uint32_t wt = wpnCheckTids[ti];
        if (wt == UINT32_MAX) continue;
        for (int ni = 0; ni < 6 && fnCnt < 20; ++ni) {
            uint64_t fn = FFFindACMethodAddr(ctx, mr->ufBase, wt, kExtraScNames[ni].name, kExtraScNames[ni].argc);
            if (!fn) continue;
            BOOL dup = NO;
            for (int p = 0; p < fnCnt; ++p) if (extraFns[p] == fn) { dup = YES; break; }
            if (!dup) extraFns[fnCnt++] = fn;
        }
    }

    for (int fi = 0; fi < fnCnt; ++fi) {
        uint64_t fn = extraFns[fi];
        if (!fn) continue;
        BOOL dup = NO;
        for (int p = 0; p < fi; ++p) if (extraFns[p] == fn) { dup = YES; break; }
        if (dup) continue;
        FFFloatHit hits[24];
        int nh = FFExtractMethodFloatHitsFollowTail(fn, hits, 24, NO);
        for (int hi = 0; hi < nh; ++hi) {
            if (hits[hi].parentOff == 0) {
                for (int ti = 0; ti < wpnTidCnt; ++ti) {
                    if (wpnCheckTids[ti] != UINT32_MAX &&
                        FFIsTypeFieldWithTType(ctx, wpnCheckTids[ti], hits[hi].fieldOff, 0x0cU)) {
                        FFAddUniqueTuningOff(ioOffsets->weaponScatterOffsets, &ioOffsets->weaponScatterCount, hits[hi].fieldOff);
                        break;
                    }
                }
            } else if (hits[hi].parentOff == ioOffsets->weaponGunFeelOffset && gunFeelTid != UINT32_MAX) {
                if (FFIsTypeFieldWithTType(ctx, gunFeelTid, hits[hi].fieldOff, 0x0cU)) {
                    FFAddUniqueTuningOff(ioOffsets->gunFeelScatterOffsets, &ioOffsets->gunFeelScatterCount, hits[hi].fieldOff);
                }
            } else if (hits[hi].parentOff == ioOffsets->weaponSubStatOffset) {
                for (int si = 0; si < 3; ++si) {
                    if (subCheckTids[si] != UINT32_MAX &&
                        FFIsTypeFieldWithTType(ctx, subCheckTids[si], hits[hi].fieldOff, 0x0cU)) {
                        FFAddUniqueTuningOff(ioOffsets->weaponSubStatScatterOffsets, &ioOffsets->weaponSubStatScatterCount, hits[hi].fieldOff);
                        break;
                    }
                }
            }
        }
    }
}

static uint32_t FFReadPageClippedInsns(uint64_t startVA, uint32_t *insOut, uint32_t maxInsns) {
    if (!startVA || !insOut || maxInsns == 0) return 0;
    uint32_t off = 0;
    BOOL flushed = NO;
    while (off < maxInsns) {
        uint64_t cur = startVA + (uint64_t)off * 4ULL;
        uint64_t pageRem = 0x4000ULL - (cur & 0x3fffULL);
        uint32_t chunkIns = (uint32_t)MIN((uint64_t)(maxInsns - off), pageRem / 4ULL);
        if (chunkIns == 0) break;
        if (!FFProcMemReadRetry(cur, insOut + off, (size_t)chunkIns * sizeof(uint32_t))) {
            if (!flushed) {
                FFProcMemFlushTLB();
                flushed = YES;
                if (FFProcMemReadRetry(cur, insOut + off, (size_t)chunkIns * sizeof(uint32_t))) {
                    off += chunkIns;
                    continue;
                }
            }
            break;
        }
        off += chunkIns;
    }
    return off;
}

static uint32_t FFReadReloadProbeInsns(uint64_t fnAddr, uint32_t *insOut, uint32_t maxInsns, uint64_t *outEntry) {
    if (!fnAddr || !insOut || maxInsns < 32) return 0;
    memset(insOut, 0, maxInsns * sizeof(uint32_t));
    uint32_t head[64] = {0};
    uint32_t headCnt = FFReadPageClippedInsns(fnAddr, head, 64U);
    if (headCnt == 0) return 0;
    uint64_t targetFn = fnAddr;
    for (uint32_t i = 0; i < headCnt; ++i) {
        if ((head[i] & 0xfc000000U) == 0x14000000U) {
            int32_t imm26 = (int32_t)(head[i] & 0x03ffffffU);
            if (imm26 & 0x02000000) imm26 -= 0x04000000;
            if (imm26 >= 64 || imm26 < 0) {
                targetFn = (uint64_t)((int64_t)(fnAddr + (uint64_t)i * 4ULL) + (int64_t)imm26 * 4LL);
                break;
            }
        }
    }
    if (outEntry) *outEntry = targetFn;
    return FFReadPageClippedInsns(targetFn, insOut, maxInsns);
}

static void FFResolveReloadAndGameVar(const FFIL2CPPContext *ctx,
                                      const FFMachORanges *mr,
                                      uint32_t playerTid,
                                      uint32_t weaponTid,
                                      uint32_t bmpiTid,
                                      uint32_t attrTid,
                                      FFGameOffsets *ioOffsets,
                                      void (^logger)(NSString *)) {
    if (!ctx || !mr || !ioOffsets) return;

    // 1. BuffWeaponReloadScale (+0x17c) & GetReloadScale / OnWeaponReloadStarted fdiv vs fmul polarity
    if (attrTid != UINT32_MAX) {
        if (!ioOffsets->attrReloadScaleOffset) {
            uint32_t fRel = FFFindFieldOffsetInType(ctx, attrTid, "BuffWeaponReloadScale", NULL);
            if (fRel != UINT32_MAX && fRel >= 0x10U && fRel < 0x1000U &&
                FFIsTypeFieldWithTType(ctx, attrTid, fRel, 0x0cU)) {
                ioOffsets->attrReloadScaleOffset = fRel;
            }
        }
        if (!ioOffsets->fnAttrGetReloadScale) {
            ioOffsets->fnAttrGetReloadScale = FFFindACMethodAddr(ctx, mr->ufBase, attrTid, "GetReloadScale", -1);
            if (!ioOffsets->fnAttrGetReloadScale) {
                ioOffsets->fnAttrGetReloadScale = FFFindACMethodAddr(ctx, mr->ufBase, attrTid, "get_BuffWeaponReloadScale", 0);
            }
        }
        if (!ioOffsets->fnAttrAddReloadScale) {
            ioOffsets->fnAttrAddReloadScale = FFFindACMethodAddr(ctx, mr->ufBase, attrTid, "AddReloadScale", -1);
        }

        uint64_t relStartedFn = (playerTid != UINT32_MAX)
            ? FFFindACMethodAddr(ctx, mr->ufBase, playerTid, "OnWeaponReloadStarted", 2) : 0;
        uint64_t relWeaponFn = (playerTid != UINT32_MAX)
            ? FFFindACMethodAddr(ctx, mr->ufBase, playerTid, "ReloadWeapon", 0) : 0;
        uint64_t relSpdFn = (playerTid != UINT32_MAX)
            ? FFFindACMethodAddr(ctx, mr->ufBase, playerTid, "OnWeaponReloadSpeedChanged", 1) : 0;
        if (!ioOffsets->fnPlayerReloadWeapon) {
            ioOffsets->fnPlayerReloadWeapon = relStartedFn ?: relWeaponFn;
        }

        if (ioOffsets->reloadScaleIsFdiv == 0 && ioOffsets->fnAttrGetReloadScale) {
            uint32_t gIns[192] = {0};
            uint64_t gEntry = ioOffsets->fnAttrGetReloadScale;
            uint32_t gCnt = FFReadReloadProbeInsns(ioOffsets->fnAttrGetReloadScale, gIns, 192U, &gEntry);
            BOOL invertedInGetter = NO;
            BOOL sawAttrLoadInGetter = NO;
            uint32_t trackedSRegMask = 0;
            uint32_t relOff = ioOffsets->attrReloadScaleOffset ?: 0x17cU;
            uint32_t xThisMask = (1U << 0);
            uint32_t firstFop = 0;

            for (uint32_t i = 0; i < gCnt; ++i) {
                uint32_t w = gIns[i];
                if (w == 0xd65f03c0U && i > 8) break;
                if ((w & 0xffe0ffe0U) == 0xaa0003e0U) { // mov xD, xM
                    uint32_t rd = w & 0x1fU, rm = (w >> 16) & 0x1fU;
                    if (rd < 31 && rm < 31) {
                        if (xThisMask & (1U << rm)) xThisMask |= (1U << rd);
                        else xThisMask &= ~(1U << rd);
                    }
                } else if ((w & 0xfc000000U) == 0x94000000U) { // bl
                    xThisMask &= ~0x0007ffffU;
                    trackedSRegMask &= ~0x0000ffffU;
                } else if ((w & 0xffc00000U) == 0xbd400000U) { // ldr sD, [xN, #imm12*4]
                    uint32_t rt = w & 0x1fU, rn = (w >> 5) & 0x1fU;
                    uint32_t foff = ((w >> 10) & 0xfffU) * 4U;
                    if (rn < 31 && (xThisMask & (1U << rn)) && foff == relOff) {
                        trackedSRegMask |= (1U << rt);
                        sawAttrLoadInGetter = YES;
                    } else {
                        trackedSRegMask &= ~(1U << rt);
                    }
                } else if ((w & 0xfffffc00U) == 0x1e204000U) { // fmov sD, sN
                    uint32_t rd = w & 0x1fU, rn = (w >> 5) & 0x1fU;
                    if (trackedSRegMask & (1U << rn)) trackedSRegMask |= (1U << rd);
                    else trackedSRegMask &= ~(1U << rd);
                } else if ((w & 0xffe0fc00U) == 0x1e201800U) { // fdiv sD, sN, sM
                    uint32_t rd = w & 0x1fU, rn = (w >> 5) & 0x1fU, rm = (w >> 16) & 0x1fU;
                    if (!firstFop && ((trackedSRegMask & ((1U << rn) | (1U << rm))) != 0)) firstFop = w;
                    if (trackedSRegMask & (1U << rm)) {
                        invertedInGetter = !invertedInGetter;
                        trackedSRegMask |= (1U << rd);
                    } else if (trackedSRegMask & (1U << rn)) {
                        trackedSRegMask |= (1U << rd);
                    } else {
                        trackedSRegMask &= ~(1U << rd);
                    }
                } else if ((w & 0xffe0fc00U) == 0x1e200800U || // fmul
                           (w & 0xffe0fc00U) == 0x1e202800U || // fadd
                           (w & 0xffe0fc00U) == 0x1e203800U || // fsub
                           (w & 0xffe0fc00U) == 0x1e204800U || // fmax
                           (w & 0xffe0fc00U) == 0x1e205800U || // fmin
                           (w & 0xffe0fc00U) == 0x1e206800U || // fmaxnm
                           (w & 0xffe0fc00U) == 0x1e207800U) { // fminnm
                    uint32_t rd = w & 0x1fU, rn = (w >> 5) & 0x1fU, rm = (w >> 16) & 0x1fU;
                    if (!firstFop && ((trackedSRegMask & ((1U << rn) | (1U << rm))) != 0)) firstFop = w;
                    if ((trackedSRegMask & (1U << rn)) || (trackedSRegMask & (1U << rm))) {
                        trackedSRegMask |= (1U << rd);
                    } else {
                        trackedSRegMask &= ~(1U << rd);
                    }
                }
            }

            uint64_t durCallers[16] = {0};
            int nDur = 0;
            if (relStartedFn) durCallers[nDur++] = relStartedFn;
            if (relWeaponFn && relWeaponFn != relStartedFn) durCallers[nDur++] = relWeaponFn;

            uint32_t scanTids[3] = {playerTid, bmpiTid, weaponTid};
            uint32_t rInsBuf[320];
            for (int ti = 0; ti < 3 && nDur < 16; ++ti) {
                uint32_t stid = scanTids[ti];
                if (stid == UINT32_MAX) continue;
                uint32_t su[24] = {0};
                if (!FFReadTypeDef(ctx, stid, su)) continue;
                uint32_t mStart = su[9], mCnt = su[16] & 0xffffU;
                if (mStart == 0xffffffffU || mCnt == 0) continue;
                for (uint32_t mk = 0; mk < mCnt && nDur < 16; ++mk) {
                    uint32_t m[10] = {0};
                    if (!FFReadMethodDef(ctx, mStart + mk, m)) break;
                    uint32_t rid = m[7] & 0xffffffU;
                    if (rid < 1 || rid > ctx->assemblyCSharpMethodCount) continue;
                    uint64_t ptr = 0;
                    if (!FFProcReadU64Retry(ctx->assemblyCSharpMethodPtrs + (uint64_t)(rid - 1) * 8ULL, &ptr)) continue;
                    if (ptr > 0 && ptr < 0x10000000ULL) ptr += mr->ufBase;
                    if (ptr < mr->textStart || ptr >= mr->textEnd) continue;
                    if (ptr == relStartedFn || ptr == relWeaponFn || ptr == relSpdFn) continue;
                    uint64_t cEntry = ptr;
                    uint32_t nIn = FFReadReloadProbeInsns(ptr, rInsBuf, 320U, &cEntry);
                    for (uint32_t ii = 0; ii < nIn; ++ii) {
                        uint64_t tgt = 0;
                        if (FFDecodeBL(cEntry + (uint64_t)ii * 4ULL, rInsBuf[ii], &tgt) &&
                            tgt == ioOffsets->fnAttrGetReloadScale) {
                            durCallers[nDur++] = ptr;
                            break;
                        }
                    }
                }
            }

            BOOL invertedAtCaller = NO;
            BOOL sawCallerOp = NO;
            uint64_t matchedCallerFn = 0;
            uint32_t matchedOpWord = 0;

            for (int ci = 0; ci < nDur && !sawCallerOp; ++ci) {
                uint64_t cfn = durCallers[ci];
                if (!cfn) continue;
                uint64_t cEntry = cfn;
                uint32_t nIn = FFReadReloadProbeInsns(cfn, rInsBuf, 320U, &cEntry);
                for (uint32_t i = 0; i < nIn; ++i) {
                    uint64_t tgt = 0;
                    if (FFDecodeBL(cEntry + (uint64_t)i * 4ULL, rInsBuf[i], &tgt) &&
                        tgt == ioOffsets->fnAttrGetReloadScale) {
                        uint32_t sMask = (1U << 0);
                        uint64_t spOffMask = 0;
                        for (uint32_t j = i + 1; j < nIn && j <= i + 96U; ++j) {
                            uint32_t wi = rInsBuf[j];
                            if ((wi & 0xfffffc00U) == 0x1e204000U) { // fmov sD, sS
                                uint32_t rd = wi & 0x1fU, rn = (wi >> 5) & 0x1fU;
                                if (sMask & (1U << rn)) sMask |= (1U << rd);
                                else sMask &= ~(1U << rd);
                            } else if ((wi & 0xffc003e0U) == 0xbd0003e0U) { // str sT, [sp, #imm12*4]
                                uint32_t rt = wi & 0x1fU, k = (wi >> 10) & 0xfffU;
                                if (k < 64 && (sMask & (1U << rt))) spOffMask |= (UINT64_C(1) << k);
                                else if (k < 64) spOffMask &= ~(UINT64_C(1) << k);
                            } else if ((wi & 0xffc003e0U) == 0xbd4003e0U) { // ldr sT, [sp, #imm12*4]
                                uint32_t rt = wi & 0x1fU, k = (wi >> 10) & 0xfffU;
                                if (k < 64 && (spOffMask & (UINT64_C(1) << k))) sMask |= (1U << rt);
                                else sMask &= ~(1U << rt);
                            } else if ((wi & 0xffe0fc00U) == 0x1e202800U || // fadd
                                       (wi & 0xffe0fc00U) == 0x1e203800U || // fsub
                                       (wi & 0xffe0fc00U) == 0x1e204800U || // fmax
                                       (wi & 0xffe0fc00U) == 0x1e205800U || // fmin
                                       (wi & 0xffe0fc00U) == 0x1e206800U || // fmaxnm
                                       (wi & 0xffe0fc00U) == 0x1e207800U) { // fminnm
                                uint32_t rd = wi & 0x1fU, rn = (wi >> 5) & 0x1fU, rm = (wi >> 16) & 0x1fU;
                                if ((sMask & (1U << rn)) || (sMask & (1U << rm))) sMask |= (1U << rd);
                                else sMask &= ~(1U << rd);
                            } else if ((wi & 0xffe0fc00U) == 0x1e201800U) { // fdiv sD, sN, sM
                                uint32_t rm = (wi >> 16) & 0x1fU;
                                if (sMask & (1U << rm)) {
                                    invertedAtCaller = YES;
                                    sawCallerOp = YES;
                                    matchedCallerFn = cfn;
                                    matchedOpWord = wi;
                                    break;
                                }
                            } else if ((wi & 0xffe0fc00U) == 0x1e200800U) { // fmul sD, sN, sM
                                uint32_t rn = (wi >> 5) & 0x1fU, rm = (wi >> 16) & 0x1fU;
                                if ((sMask & (1U << rn)) || (sMask & (1U << rm))) {
                                    invertedAtCaller = NO;
                                    sawCallerOp = YES;
                                    matchedCallerFn = cfn;
                                    matchedOpWord = wi;
                                    break;
                                }
                            }
                        }
                        if (sawCallerOp) break;
                    }
                }
            }

            if (matchedCallerFn && !ioOffsets->fnPlayerReloadWeapon) {
                ioOffsets->fnPlayerReloadWeapon = matchedCallerFn;
            }
            if (sawCallerOp) {
                // mode 1 = speed (>1 faster); mode 2 = duration (<1 faster)
                ioOffsets->reloadScaleIsFdiv = (invertedInGetter ^ invertedAtCaller) ? 1 : 2;
            } else if (ioOffsets->attrReloadScaleOffset != 0) {
                // BuffWeaponReloadScale (+0x17c, default 1.0) empirical duration factor (< 1.0 = faster reload)
                ioOffsets->reloadScaleIsFdiv = 2;
            }

            static uint64_t sLoggedRelFn = 0;
            uint64_t sig = ioOffsets->fnAttrGetReloadScale ^ matchedCallerFn ^
                           ((uint64_t)ioOffsets->reloadScaleIsFdiv << 40) ^
                           ((uint64_t)(gIns[0] != 0) << 44) ^
                           ((uint64_t)(sawAttrLoadInGetter ? 1 : 0) << 45) ^
                           ((uint64_t)firstFop << 16);
            if (logger && sLoggedRelFn != sig) {
                sLoggedRelFn = sig;
                FFLog(logger, @"[ReloadProbe] attrOff=%#x getFn=%#llx addFn=%#llx relFn=%#llx sawAttr=%d invG=%d invC=%d saw=%d mode=%u fop=%#08x cop=%#08x g0=%#08x",
                      relOff, ioOffsets->fnAttrGetReloadScale, ioOffsets->fnAttrAddReloadScale,
                      matchedCallerFn ?: ioOffsets->fnPlayerReloadWeapon,
                      sawAttrLoadInGetter ? 1 : 0, invertedInGetter ? 1 : 0,
                      invertedAtCaller ? 1 : 0, sawCallerOp ? 1 : 0,
                      (unsigned)ioOffsets->reloadScaleIsFdiv, firstFop, matchedOpWord, gIns[0]);
            }
        }
    }

    // 2. GameVarDef::FireIntervalScaleBuffECA_AccumulateLowerBound & TakeDamageStartFireIntervalCheck live read
    uint32_t gvTid = FFFindTypeDef(ctx, "COW", "GameVarDef");
    if (gvTid == UINT32_MAX) gvTid = FFFindTypeDef(ctx, "COW.GamePlay", "GameVarDef");
    if (gvTid == UINT32_MAX) gvTid = FFFindTypeDef(ctx, "", "GameVarDef");
    if (gvTid != UINT32_MAX) {
        uint32_t lbTypeIdx = UINT32_MAX, tdTypeIdx = UINT32_MAX;
        uint32_t lbOff = FFFindFieldOffsetInType(ctx, gvTid, "FireIntervalScaleBuffECA_AccumulateLowerBound", &lbTypeIdx);
        uint32_t tdOff = FFFindFieldOffsetInType(ctx, gvTid, "TakeDamageStartFireIntervalCheck", &tdTypeIdx);
        uint32_t chkAllOff = FFFindFieldOffsetInType(ctx, gvTid, "CheckFireIntervalForAllWeapons", NULL);
        uint32_t chkSnpOff = FFFindFieldOffsetInType(ctx, gvTid, "CheckFireIntervalForSniper", NULL);
        uint32_t lbTT = 0, tdTT = 0;
        BOOL hasLb = (lbOff != UINT32_MAX && lbTypeIdx != UINT32_MAX &&
                      FFReadIl2CppTypeInfo(ctx, lbTypeIdx, &lbTT, NULL) && lbTT == 0x0cU);
        BOOL hasTd = (tdOff != UINT32_MAX && tdTypeIdx != UINT32_MAX &&
                      FFReadIl2CppTypeInfo(ctx, tdTypeIdx, &tdTT, NULL) && tdTT == 0x0cU);

        if (ioOffsets->gameVarDefTiRVA == 0) {
            uint32_t gu[24] = {0};
            if (FFReadTypeDef(ctx, gvTid, gu)) {
                uint32_t mStart = gu[9], mCnt = gu[16] & 0xffffU;
                uint64_t upperData = MAX(mr->dataEnd, mr->dataConstEnd);
                uint64_t lowerData = (mr->dataStart && mr->dataConstStart)
                    ? MIN(mr->dataStart, mr->dataConstStart)
                    : (mr->dataStart ? mr->dataStart : mr->dataConstStart);
                for (uint32_t mk = 0; mk < mCnt && mk < 32U && ioOffsets->gameVarDefTiRVA == 0; ++mk) {
                    uint32_t m[10] = {0};
                    if (!FFReadMethodDef(ctx, mStart + mk, m)) break;
                    uint32_t rid = m[7] & 0xffffffU;
                    if (rid < 1 || rid > ctx->assemblyCSharpMethodCount) continue;
                    uint64_t mPtr = 0;
                    if (!FFProcReadU64Retry(ctx->assemblyCSharpMethodPtrs + (uint64_t)(rid - 1) * 8ULL, &mPtr)) continue;
                    if (mPtr > 0 && mPtr < 0x10000000ULL) mPtr += mr->ufBase;
                    if (mPtr < mr->textStart || mPtr >= mr->textEnd) continue;
                    uint32_t ins[48] = {0};
                    if (!FFProcMemReadRetry(mPtr, ins, sizeof(ins))) continue;
                    for (int ii = 0; ii < 47; ++ii) {
                        uint64_t slot = 0;
                        if ((FFDecodeADRPLdr(mPtr + (uint64_t)ii * 4ULL, ins[ii], ins[ii + 1], &slot, NULL) ||
                             FFDecodeADRPAdd(mPtr + (uint64_t)ii * 4ULL, ins[ii], ins[ii + 1], &slot, NULL)) &&
                            slot >= lowerData && slot < upperData) {
                            uint64_t candRVA = slot - mr->ufBase;
                            if (FFVerifyLiveTypeInfoExact(mr->ufBase, candRVA, ioOffsets->il2cppClassNameOffset,
                                                          "COW", "GameVarDef") ||
                                FFVerifyInitializedTypeInfoName(mr->ufBase, candRVA, ioOffsets->il2cppClassNameOffset, "GameVarDef")) {
                                ioOffsets->gameVarDefTiRVA = candRVA;
                                break;
                            }
                        }
                    }
                }
            }
        }
        if (ioOffsets->gameVarDefTiRVA != 0) {
            uint64_t clsPtr = 0, sf = 0;
            uint32_t cctor = 0;
            if (FFProcReadU64Retry(mr->ufBase + ioOffsets->gameVarDefTiRVA, &clsPtr)) {
                clsPtr &= 0x0000ffffffffffffULL;
                if (clsPtr >= 0x100000000ULL && clsPtr < 0x0000800000000000ULL &&
                    FFProcReadU32Retry(clsPtr + 0xe0U, &cctor) && cctor != 0 &&
                    FFProcReadU64Retry(clsPtr + 0xb8U, &sf)) {
                    sf &= 0x0000ffffffffffffULL;
                    if (sf >= 0x100000000ULL && sf < 0x0000800000000000ULL) {
                        float lbVal = 0.0f, tdVal = 0.0f;
                        uint8_t chkAll = 0, chkSnp = 0;
                        if (hasLb && FFProcMemReadRetry(sf + lbOff, &lbVal, sizeof(lbVal)) &&
                            isfinite(lbVal) && lbVal >= 0.30f && lbVal <= 0.98f) {
                            ioOffsets->gameVarFireIntervalLowerBound = lbVal;
                        }
                        if (hasTd && FFProcMemReadRetry(sf + tdOff, &tdVal, sizeof(tdVal)) &&
                            isfinite(tdVal) && tdVal >= 0.30f && tdVal <= 1.50f) {
                            ioOffsets->gameVarTakeDmgFireIntervalCheck = tdVal;
                        }
                        if (chkAllOff != UINT32_MAX) FFProcMemReadRetry(sf + chkAllOff, &chkAll, 1);
                        if (chkSnpOff != UINT32_MAX) FFProcMemReadRetry(sf + chkSnpOff, &chkSnp, 1);
                        ioOffsets->gameVarCheckAll = chkAll;
                        ioOffsets->gameVarCheckSniper = chkSnp;
                        static float sLoggedLB = -1.0f, sLoggedTD = -1.0f;
                        if (logger && (fabsf(sLoggedLB - ioOffsets->gameVarFireIntervalLowerBound) > 0.001f ||
                                       fabsf(sLoggedTD - ioOffsets->gameVarTakeDmgFireIntervalCheck) > 0.001f)) {
                            sLoggedLB = ioOffsets->gameVarFireIntervalLowerBound;
                            sLoggedTD = ioOffsets->gameVarTakeDmgFireIntervalCheck;
                            FFLog(logger, @"[GameVar] fiLB=%.3f tdCheck=%.3f all=%u snp=%u tiRVA=%#llx",
                                  ioOffsets->gameVarFireIntervalLowerBound,
                                  ioOffsets->gameVarTakeDmgFireIntervalCheck,
                                  (unsigned)chkAll, (unsigned)chkSnp, ioOffsets->gameVarDefTiRVA);
                        }
                    }
                }
            }
        }
    }
}

#pragma mark - Disk Cache (per UnityFramework LC_UUID)

static void FFRelocateOffsetsCodePtrs(FFGameOffsets *o, uint64_t ufBase, BOOL toRVA) {
    if (!o || !ufBase) return;
    uint64_t *ptrs[] = {
        &o->fnAttrFireInterval1, &o->fnAttrFireInterval1Set,
        &o->fnAttrFireInterval2, &o->fnAttrFireIntervalSkill, &o->fnAttrScatterRate,
        &o->fnWpnFireInterval1, &o->fnWpnFireInterval2,
        &o->fnWpnScatter, &o->fnWpnScatter2, &o->fnWpnScatter3, &o->fnWpnScatter4,
        &o->fnWpnGunFeelGetter,
        &o->fnBmpiFireInterval1, &o->fnBmpiFireInterval2, &o->fnBmpiScatter,
        &o->fnJkcdFireInterval1, &o->fnJkcdFireInterval2, &o->fnJkcdScatter,
        &o->fnCbepFireInterval1,
        &o->fnAttrGetIsAmmoFree, &o->fnAttrSetIsAmmoFree,
        &o->fnWpnGetCurAmmo, &o->fnWpnSetCurAmmo,
        &o->weaponOrigAimFn, &o->weaponLgbkFn, &o->silentGadgetFn,
        &o->fnAttrGetReloadScale, &o->fnAttrAddReloadScale, &o->fnPlayerReloadWeapon,
        &o->weaponOrigScatterFn, &o->weaponOrigScatterKglFn, &o->weaponOrigScatterLoejFn, &o->zeroFloatGadgetFn,
        &o->mmekOrigScatterFn1, &o->mmekOrigScatterFn2, &o->voidRetGadgetFn
    };
    for (size_t i = 0; i < sizeof(ptrs) / sizeof(ptrs[0]); ++i) {
        uint64_t v = *ptrs[i];
        if (!v) continue;
        if (toRVA) {
            *ptrs[i] = (v >= ufBase) ? (v - ufBase) : ((v < 0x40000000ULL) ? v : 0);
        } else {
            *ptrs[i] = (v < 0x40000000ULL) ? (ufBase + v) : 0;
        }
    }
}

static NSString *FFCachePathForUUID(const uint8_t uuid[16]) {
    NSMutableString *hex = [NSMutableString stringWithCapacity:32];
    for (int i = 0; i < 16; ++i) [hex appendFormat:@"%02x", uuid[i]];
    NSString *docs = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    return [docs stringByAppendingPathComponent:[NSString stringWithFormat:@"ff_offsets_v30_%@.plist", hex]];
}

static BOOL FFLoadCachedOffsets(const uint8_t uuid[16], uint64_t ufBase, FFGameOffsets *outOffsets) {
    NSData *d = [NSData dataWithContentsOfFile:FFCachePathForUUID(uuid)];
    if (d.length != sizeof(FFGameOffsets)) return NO;
    FFGameOffsets tmp = {0};
    [d getBytes:&tmp length:sizeof(tmp)];
    tmp.resolvedSourceSummary = nil;
    FFRelocateOffsetsCodePtrs(&tmp, ufBase, NO);
    if (!tmp.valid || !tmp.completeDynamic ||
        !tmp.hasCoreTypeDefs || !tmp.hasMatchCollections ||
        !tmp.hasVerifiedTypeInfos || !tmp.hasGunFeelTunings ||
        (tmp.matchPlayerDictCount == 0 && tmp.matchPlayerListCount == 0 && tmp.matchPlayerHashSetCount == 0) ||
        (tmp.gunFeelRecoilCount == 0 && tmp.gunFeelScatterCount == 0) ||
        !tmp.cameraManagerRVA || !tmp.gameFacadeTypeInfoRVA ||
        !tmp.matchGameTypeInfoRVA || !tmp.baseGameTypeInfoRVA || !tmp.playerTypeInfoRVA ||
        tmp.matchGameTypeInfoRVA == tmp.gameFacadeTypeInfoRVA ||
        !tmp.playerTeamByteOffset || !tmp.gblbSightFlagOffset || !tmp.weaponStateMgrOffset ||
        !tmp.playerBoneResolverOffset || !tmp.boneResolverDictOffset ||
        !tmp.entityCachedTransformDictOffset ||
        !tmp.playerLastUpdateAimingTimeOffset || !tmp.playerLastAimInfoOffset ||
        !tmp.playerAuxAimInfoOffset || !tmp.playerLastAimAdjustedOffset ||
        !tmp.playerAimAdjustWaitFlagOffset || !tmp.playerForceUpdateAimingFlagOffset ||
        !tmp.playerLastAimTargetOffset || !tmp.playerEAimAssistOffset ||
        !tmp.aimInfoColliderOffset || !tmp.aimInfoPointOffset ||
        !tmp.aimInfoStartPosOffset || !tmp.aimInfoTraceVecOffset ||
        !tmp.springRotActiveOffset || !tmp.shakeCtrlActiveOffset ||
        !tmp.weaponStateObjOffset || !tmp.weaponStateIsFiringOffset ||
        !tmp.weaponSubStatOffset || tmp.weaponSubStatFloatCount == 0 ||
        !tmp.weaponHitInfoOffset || !tmp.bmpiUseLastAimOffset ||
        !tmp.weaponTssFireIntervalOffset || !tmp.weaponTssScatterOffset ||
        !tmp.weaponGunFeelOffset ||
        !tmp.attrIsAmmoFreeOffset || !tmp.weaponCurAmmoOffset ||
        !tmp.weaponAimVtableOffset || !tmp.weaponOrigAimFn || !tmp.silentGadgetFn ||
        (tmp.silentGadgetMode == 1 && tmp.silentGadgetVecOff >= 0x568U && tmp.silentGadgetVecOff < 0x5a8U) ||
        (tmp.silentGadgetMode == 3 && tmp.silentGadgetStaticTiRVA == 0) ||
        !tmp.weaponScatterVtableOffset || !tmp.weaponOrigScatterFn || !tmp.zeroFloatGadgetFn ||
        !tmp.voidRetGadgetFn || !tmp.attrReloadScaleOffset ||
        !tmp.gameVarDefTiRVA) return NO;
    tmp.weaponIsSightingOffset = 0; // guard against any stale tracer byte
    tmp.resolvedSourceSummary = @"Động (Cache)";
    *outOffsets = tmp;
    return YES;
}

static void FFSaveCachedOffsets(const uint8_t uuid[16], uint64_t ufBase, const FFGameOffsets *o) {
    if (!o || !ufBase || !o->valid || !o->completeDynamic || !o->hasCoreTypeDefs ||
        !o->hasMatchCollections || !o->hasVerifiedTypeInfos || !o->hasGunFeelTunings ||
        !o->silentGadgetFn || !o->zeroFloatGadgetFn || !o->voidRetGadgetFn ||
        !o->attrIsAmmoFreeOffset || !o->weaponCurAmmoOffset || !o->gameVarDefTiRVA ||
        (o->silentGadgetMode == 3 && o->silentGadgetStaticTiRVA == 0) ||
        (o->silentGadgetMode == 1 && o->silentGadgetVecOff >= 0x568U && o->silentGadgetVecOff < 0x5a8U)) {
        return;
    }
    FFGameOffsets copy = *o;
    copy.resolvedSourceSummary = nil;
    FFRelocateOffsetsCodePtrs(&copy, ufBase, YES);
    NSData *d = [NSData dataWithBytes:&copy length:sizeof(copy)];
    [d writeToFile:FFCachePathForUUID(uuid) atomically:YES];
}

#pragma mark - Public Dynamic Resolver

BOOL FFResolveDynamicOffsets(const FFTargetProcessInfo *procInfo,
                             FFGameOffsets *outOffsets,
                             void (^logger)(NSString *),
                             NSString **outError) {
    if (!procInfo || !procInfo->unityFrameworkBase || !outOffsets) {
        if (outError) *outError = @"Thiếu thông tin UnityFramework";
        return NO;
    }

    FFPopulateBaselineOffsets(outOffsets);

    if (procInfo->hasUUID && FFLoadCachedOffsets(procInfo->unityFrameworkUUID, procInfo->unityFrameworkBase, outOffsets)) {
        FFLog(logger, @"Offset Cache HIT (UUID matched%@) -> sẵn sàng tức thì",
              outOffsets->hasFullCombatTunings ? @" + Tunings" : @"");
        return YES;
    }

    FFProcMemFlushTLB();

    FFMachORanges mr = {0};
    if (!FFParseMachORanges(procInfo->unityFrameworkBase, &mr)) {
        FFLog(logger, @"Mach-O range parse failed (UF=%#llx) -> sẽ quét lại module", procInfo->unityFrameworkBase);
        if (outError) *outError = @"Mach-O range parse failed";
        return NO;
    }

    // 1. Dynamically locate Unity C++ Camera & Transform internals (cached in-memory per PID/UF base for fast retries)
    static pid_t sIcallPID = 0;
    static uint64_t sIcallUF = 0;
    static uint64_t sICamMgrRVA = 0, sICamVecRVA = 0;
    static uint64_t sIIdFlagRVA = 0, sIIdOpenRVA = 0, sIIdTreeRVA = 0;
    static uint32_t sICamFovOff = 0, sICamDirtyOff = 0, sITfDataOff = 0, sITfIdxOff = 0;
    if (sIcallPID == procInfo->pid && sIcallUF == procInfo->unityFrameworkBase && sICamMgrRVA != 0) {
        outOffsets->cameraManagerRVA = sICamMgrRVA;
        if (sICamVecRVA) outOffsets->cameraManagerVecRVA = sICamVecRVA;
        if (sIIdFlagRVA && sIIdOpenRVA && sIIdTreeRVA) {
            outOffsets->instanceIdFlagRVA = sIIdFlagRVA;
            outOffsets->instanceIdOpenHashRVA = sIIdOpenRVA;
            outOffsets->instanceIdTreeRVA = sIIdTreeRVA;
        }
        if (sICamFovOff) outOffsets->cameraFieldOfViewOffset = sICamFovOff;
        if (sICamDirtyOff) outOffsets->cameraDirtyFlagsOffset = sICamDirtyOff;
        if (sITfDataOff) {
            outOffsets->transformDataOffset = sITfDataOff;
            outOffsets->transformIndexOffset = sITfIdxOff;
        }
    } else {
    uint64_t camGetMainFn = FFFindICallNativeFn(&mr, "UnityEngine.Camera::get_main");
    if (camGetMainFn) {
        uint32_t insns[16] = {0};
        if (FFProcMemReadRetry(camGetMainFn, insns, sizeof(insns))) {
            uint64_t hop1 = 0;
            for (int i = 0; i < 8; ++i) {
                if (FFDecodeBL(camGetMainFn + i * 4ULL, insns[i], &hop1)) {
                    uint32_t h1Insns[12] = {0};
                    if (FFProcMemReadRetry(hop1, h1Insns, sizeof(h1Insns))) {
                        uint64_t mgrGlobal = 0;
                        if (FFDecodeADRPLdr(hop1, h1Insns[0], h1Insns[1], &mgrGlobal, NULL) && mgrGlobal > mr.ufBase) {
                            outOffsets->cameraManagerRVA = mgrGlobal - mr.ufBase;
                            FFLog(logger, @"Dynamic CameraManager RVA = %#llx", outOffsets->cameraManagerRVA);
                        } else {
                            for (int j = 0; j < 8; ++j) {
                                uint64_t getCamMgrFn = 0;
                                if (FFDecodeBL(hop1 + j * 4ULL, h1Insns[j], &getCamMgrFn)) {
                                    uint32_t mgrInsns[4] = {0};
                                    if (FFProcMemReadRetry(getCamMgrFn, mgrInsns, sizeof(mgrInsns)) &&
                                        FFDecodeADRPLdr(getCamMgrFn, mgrInsns[0], mgrInsns[1], &mgrGlobal, NULL) &&
                                        mgrGlobal > mr.ufBase) {
                                        outOffsets->cameraManagerRVA = mgrGlobal - mr.ufBase;
                                        FFLog(logger, @"Dynamic CameraManager RVA = %#llx", outOffsets->cameraManagerRVA);
                                        break;
                                    }
                                }
                            }
                        }
                    }
                    if (outOffsets->cameraManagerRVA) break;
                }
            }
        }
    }

    uint64_t camCountFn = FFFindICallNativeFn(&mr, "UnityEngine.Camera::GetAllCamerasCount");
    if (camCountFn) {
        uint32_t insns[16] = {0};
        if (FFProcMemReadRetry(camCountFn, insns, sizeof(insns))) {
            for (int i = 0; i < 8; ++i) {
                uint64_t inner = 0;
                if (FFDecodeBL(camCountFn + i * 4ULL, insns[i], &inner)) {
                    uint32_t mInsns[8] = {0};
                    uint64_t vecGlobal = 0;
                    if (FFProcMemReadRetry(inner, mInsns, sizeof(mInsns)) &&
                        FFDecodeADRPLdr(inner, mInsns[0], mInsns[1], &vecGlobal, NULL) &&
                        vecGlobal > mr.ufBase) {
                        outOffsets->cameraManagerVecRVA = vecGlobal - mr.ufBase;
                        FFLog(logger, @"Dynamic CameraManagerVec RVA = %#llx", outOffsets->cameraManagerVecRVA);
                        break;
                    }
                }
            }
        }
    }

    uint64_t camCurFn = FFFindICallNativeFn(&mr, "UnityEngine.Camera::get_current");
    if (camCurFn) {
        uint32_t insns[24] = {0};
        if (FFProcMemReadRetry(camCurFn, insns, sizeof(insns))) {
            for (int i = 4; i < 20; ++i) {
                uint64_t lookupFn = 0;
                if (!FFDecodeBL(camCurFn + i * 4ULL, insns[i], &lookupFn)) continue;
                uint32_t lInsns[48] = {0};
                if (!FFProcMemReadRetry(lookupFn, lInsns, sizeof(lInsns))) continue;
                uint64_t flagG = 0, openG = 0, treeG = 0;
                for (int k = 0; k + 3 < 48; ++k) {
                    uint64_t addr = 0;
                    if (FFDecodeADRPAdd(lookupFn + k * 4ULL, lInsns[k], lInsns[k + 1], &addr, NULL) &&
                        addr >= mr.dataStart) {
                        uint32_t next = lInsns[k + 2];
                        if ((next & 0xffc00000U) == 0x39400000U && !flagG) flagG = addr;
                        else if ((next & 0xffc00000U) == 0xf9400000U) {
                            if (!openG) openG = addr;
                            else if (!treeG) treeG = addr;
                        }
                    }
                }
                if (flagG && openG && treeG) {
                    outOffsets->instanceIdFlagRVA = flagG - mr.ufBase;
                    outOffsets->instanceIdOpenHashRVA = openG - mr.ufBase;
                    outOffsets->instanceIdTreeRVA = treeG - mr.ufBase;
                    FFLog(logger, @"Dynamic IdMap flag=%#llx open=%#llx tree=%#llx",
                          outOffsets->instanceIdFlagRVA, outOffsets->instanceIdOpenHashRVA, outOffsets->instanceIdTreeRVA);
                    break;
                }
            }
        }
    }

    uint64_t camSetFovFn = FFFindICallNativeFn(&mr, "UnityEngine.Camera::set_fieldOfView");
    if (camSetFovFn) {
        uint32_t insns[48] = {0};
        if (FFProcMemReadRetry(camSetFovFn, insns, sizeof(insns))) {
            for (int i = 10; i < 46; ++i) {
                uint64_t setFovImpl = 0;
                if (FFDecodeBL(camSetFovFn + i * 4ULL, insns[i], &setFovImpl)) {
                    uint32_t fInsns[64] = {0};
                    BOOL gotFov = NO;
                    if (FFProcMemReadRetry(setFovImpl, fInsns, sizeof(fInsns))) {
                        for (int k = 0; k < 64; ++k) {
                            uint32_t ins = fInsns[k];
                            // str s*, [x19, #imm] (0xbd000000)
                            if ((ins & 0xffc00000U) == 0xbd000000U && ((ins >> 5) & 0x1f) == 19) {
                                uint32_t off = ((ins >> 10) & 0xfffU) * 4U;
                                if (off >= 0x100 && off <= 0x300) {
                                    outOffsets->cameraFieldOfViewOffset = off;
                                    gotFov = YES;
                                }
                            }
                            // strh w*, [x19, #imm] (0x79000000)
                            if ((ins & 0xffc00000U) == 0x79000000U && ((ins >> 5) & 0x1f) == 19) {
                                uint32_t off = ((ins >> 10) & 0xfffU) * 2U;
                                if (off >= 0x400 && off <= 0x600) {
                                    outOffsets->cameraDirtyFlagsOffset = off;
                                }
                            }
                        }
                    }
                    if (gotFov) break;
                }
            }
        }
    }

    uint64_t tfGetPosFn = FFFindICallNativeFn(&mr, "UnityEngine.Transform::get_position_Injected");
    if (tfGetPosFn) {
        uint32_t insns[36] = {0};
        if (FFProcMemReadRetry(tfGetPosFn, insns, sizeof(insns))) {
            for (int i = 20; i < 35; ++i) {
                uint64_t getPosImpl = 0;
                if (FFDecodeBL(tfGetPosFn + i * 4ULL, insns[i], &getPosImpl)) {
                    uint32_t gInsns[12] = {0};
                    if (FFProcMemReadRetry(getPosImpl, gInsns, sizeof(gInsns))) {
                        uint64_t getAccessFn = 0;
                        if (FFDecodeBL(getPosImpl + 16, gInsns[4], &getAccessFn)) {
                            uint32_t aInsns[20] = {0};
                            if (FFProcMemReadRetry(getAccessFn, aInsns, sizeof(aInsns))) {
                                for (int k = 8; k < 18; ++k) {
                                    if ((aInsns[k] & 0xffc00000U) == 0xf9400000U &&
                                        ((aInsns[k] >> 5) & 0x1f) == 19) {
                                        uint32_t off = ((aInsns[k] >> 10) & 0xfffU) * 8U;
                                        if (off >= 0x20 && off <= 0x60) {
                                            if (outOffsets->transformDataOffset == 0x38 || off < outOffsets->transformDataOffset)
                                                outOffsets->transformDataOffset = off;
                                        }
                                    }
                                }
                                outOffsets->transformIndexOffset = outOffsets->transformDataOffset + 8;
                            }
                        }
                    }
                    break;
                }
            }
        }
    }
    sIcallPID = procInfo->pid;
    sIcallUF = procInfo->unityFrameworkBase;
    sICamMgrRVA = outOffsets->cameraManagerRVA;
    sICamVecRVA = outOffsets->cameraManagerVecRVA;
    sIIdFlagRVA = outOffsets->instanceIdFlagRVA;
    sIIdOpenRVA = outOffsets->instanceIdOpenHashRVA;
    sIIdTreeRVA = outOffsets->instanceIdTreeRVA;
    sICamFovOff = outOffsets->cameraFieldOfViewOffset;
    sICamDirtyOff = outOffsets->cameraDirtyFlagsOffset;
    sITfDataOff = outOffsets->transformDataOffset;
    sITfIdxOff = outOffsets->transformIndexOffset;
    }

    // 2. Parse live global-metadata.dat & MetadataRegistration
    FFIL2CPPContext ctx = {0};
    if (FFInitIL2CPPContext(procInfo, &mr, &ctx, logger)) {
        outOffsets->fromDynamicResolver = YES;

        uint32_t facadeTid = FFFindTypeDef(&ctx, "COW", "GameFacade");
        uint32_t matchGameTid = FFFindTypeDef(&ctx, "COW", "MatchGame");
        uint32_t playerTid = FFFindTypeDef(&ctx, "COW.GamePlay", "Player");
        uint32_t atkTid = FFFindTypeDef(&ctx, "COW.GamePlay", "AttackableEntity");
        uint32_t repTid = FFFindTypeDef(&ctx, "GCommon", "ReplicationEntity");
        uint32_t repPoolTid = FFFindTypeDef(&ctx, "GCommon", "ReplicationDataPool");
        uint32_t repDataTid = FFFindTypeDef(&ctx, "GCommon", "ReplicationData");
        uint32_t tfNodeTid = FFFindTypeDef(&ctx, "GCommon", "TransformNode");
        uint32_t entityTid = FFFindTypeDef(&ctx, "GCommon", "Entity");
        if (entityTid != UINT32_MAX) {
            uint32_t fCachedDic = FFFindFieldOffsetInType(&ctx, entityTid, "m_cachedTransformNodeDic", NULL);
            if (fCachedDic != UINT32_MAX && fCachedDic >= 0x20 && fCachedDic <= 0x100) {
                outOffsets->entityCachedTransformDictOffset = fCachedDic;
            }
        }
        uint32_t followCamTid = FFFindTypeDef(&ctx, "COW.GamePlay", "FollowCamera");
        uint32_t fovLerpTid = FFFindTypeDef(&ctx, "COW.GamePlay", "INFAMJJMHMD");
        uint32_t camCtrlTid = FFFindTypeDef(&ctx, "COW.GamePlay", "CameraControllerManager");
        uint32_t camBaseTid = FFFindTypeDef(&ctx, "COW.GamePlay", "CameraControllerBase");
        uint32_t uchTid = FFFindTypeDef(&ctx, "GCommon", "UserControlHandler");
        uint32_t vbTid = FFFindTypeDef(&ctx, "", "VirtualButton");
        uint32_t avatarMgrTid = FFFindTypeDef(&ctx, "COW.GamePlay", "AvatarManager");
        uint32_t iceWallTid = FFFindTypeDef(&ctx, "COW.GamePlay", "IceWall");
        uint32_t lvlIceWallTid = FFFindTypeDef(&ctx, "COW.GamePlay", "LevelIceWall");

        uint64_t resolvedFacadeRVA = 0;
        uint64_t resolvedMatchGameRVA = 0;
        uint64_t resolvedBaseGameRVA = 0;
        uint64_t resolvedPlayerRVA = 0;
        BOOL matchColsDiscovered = NO;
        BOOL resolvedAimTime = NO;
        BOOL resolvedAimWaitFlag = NO;
        BOOL resolvedForceAimFlag = NO;
        BOOL resolvedSubStat = NO;
        BOOL resolvedWpnHitInfo = NO;
        BOOL resolvedBmpiUseLastAim = NO;
        BOOL resolvedTssFire = NO;
        BOOL resolvedTssScatter = NO;

        if (facadeTid != UINT32_MAX) {
            uint32_t fOff = FFFindFieldOffsetInType(&ctx, facadeTid, "CurrentMatchGame", NULL);
            if (fOff != UINT32_MAX) outOffsets->gameFacadeCurrentMatchGameOffset = fOff;

            // Find GameFacade_TypeInfo & MatchGame_TypeInfo slots in __bss from GameFacade::CurrentMatch
            // Continuously track register values across the entire body (never stop early on GameFacade match!)
            // and require `ldrb w*, [xCls, #0x130]`'s base register itself to trace directly back to the slot.
            uint64_t curMatchAddr = FFFindACMethodAddr(&ctx, mr.ufBase, facadeTid, "CurrentMatch", 0);
            if (curMatchAddr) {
                uint32_t insns[96] = {0};
                if (FFProcMemReadRetry(curMatchAddr, insns, sizeof(insns))) {
                    uint64_t regSlot[32] = {0};
                    uint64_t regLoadedClassSlot[32] = {0};
                    uint32_t matchFieldOff = outOffsets->gameFacadeCurrentMatchGameOffset;
                    for (int i = 0; i < 95; ++i) {
                        uint32_t ins = insns[i];
                        uint64_t tiSlot = 0;
                        uint32_t reg = 0;
                        if (FFDecodeADRPAdd(curMatchAddr + (uint64_t)i * 4ULL, ins, insns[i + 1], &tiSlot, &reg) &&
                            tiSlot >= mr.dataStart && reg < 31) {
                            regSlot[reg] = tiSlot;
                            regLoadedClassSlot[reg] = 0;
                        }
                        if ((ins & 0xfc000000U) == 0x94000000U) {
                            for (int r = 0; r <= 17; ++r) {
                                regSlot[r] = 0;
                                regLoadedClassSlot[r] = 0;
                            }
                        }
                        if ((ins & 0xffc00000U) == 0xf9400000U) {
                            uint32_t rd = ins & 0x1fU;
                            uint32_t rn = (ins >> 5) & 0x1fU;
                            uint32_t imm = ((ins >> 10) & 0xfffU) * 8U;
                            if (imm == 0 && rd < 31 && rn < 31 && regSlot[rn] >= mr.dataStart) {
                                regLoadedClassSlot[rd] = regSlot[rn];
                            } else if (!resolvedFacadeRVA &&
                                       imm == outOffsets->il2cppClassStaticFieldsOffset &&
                                       rn < 31 && regLoadedClassSlot[rn] >= mr.dataStart &&
                                       i + 1 < 96) {
                                uint32_t nextInsn = insns[i + 1];
                                if ((nextInsn & 0xffc00000U) == 0xf9400000U &&
                                    ((nextInsn >> 5) & 0x1fU) == rd &&
                                    ((nextInsn >> 10) & 0xfffU) * 8U == matchFieldOff) {
                                    uint64_t candRVA = regLoadedClassSlot[rn] - mr.ufBase;
                                    if (FFVerifyInitializedTypeInfoName(mr.ufBase, candRVA,
                                                                        outOffsets->il2cppClassNameOffset,
                                                                        "GameFacade")) {
                                        resolvedFacadeRVA = candRVA;
                                    }
                                }
                            }
                        }
                        if (!resolvedMatchGameRVA &&
                            (ins & 0xffc00000U) == 0x39400000U &&
                            ((ins >> 10) & 0xfffU) == 0x130U) {
                            uint32_t clsReg = (ins >> 5) & 0x1fU;
                            if (clsReg < 31 && regLoadedClassSlot[clsReg] >= mr.dataStart) {
                                uint64_t candRVA = regLoadedClassSlot[clsReg] - mr.ufBase;
                                uint64_t gfRef = resolvedFacadeRVA ?: outOffsets->gameFacadeTypeInfoRVA;
                                if (candRVA != gfRef &&
                                    FFVerifyInitializedTypeInfoName(mr.ufBase, candRVA,
                                                                        outOffsets->il2cppClassNameOffset,
                                                                        "MatchGame")) {
                                    resolvedMatchGameRVA = candRVA;
                                }
                            }
                        }
                    }
                    if (resolvedFacadeRVA) {
                        outOffsets->gameFacadeTypeInfoRVA = resolvedFacadeRVA;
                        FFLog(logger, @"Dynamic GameFacade_TypeInfo RVA = %#llx", outOffsets->gameFacadeTypeInfoRVA);
                    }
                    if (resolvedMatchGameRVA) {
                        outOffsets->matchGameTypeInfoRVA = resolvedMatchGameRVA;
                        FFLog(logger, @"Dynamic MatchGame_TypeInfo RVA = %#llx", outOffsets->matchGameTypeInfoRVA);
                    }
                }
            }
        }

        uint32_t baseGameTid = FFFindTypeDef(&ctx, "GCommon", "BaseGame");
        if (baseGameTid != UINT32_MAX) {
            uint64_t getEntAddr = FFFindACMethodAddr(&ctx, mr.ufBase, baseGameTid, "GetEntityByUniqueID", 1);
            if (getEntAddr) {
                uint32_t insns[32] = {0};
                if (FFProcMemReadRetry(getEntAddr, insns, sizeof(insns))) {
                    for (int i = 0; i + 2 < 32; ++i) {
                        uint64_t tiSlot = 0;
                        if (FFDecodeADRPAdd(getEntAddr + i * 4ULL, insns[i], insns[i + 1], &tiSlot, NULL) &&
                            tiSlot >= mr.dataStart) {
                            uint64_t candRVA = tiSlot - mr.ufBase;
                            if (FFVerifyInitializedTypeInfoName(mr.ufBase, candRVA,
                                                                outOffsets->il2cppClassNameOffset,
                                                                "BaseGame")) {
                                resolvedBaseGameRVA = candRVA;
                                outOffsets->baseGameTypeInfoRVA = candRVA;
                                FFLog(logger, @"Dynamic BaseGame_TypeInfo RVA = %#llx", outOffsets->baseGameTypeInfoRVA);
                            }
                            break;
                        }
                    }
                }
            }
        }

        if (playerTid != UINT32_MAX) {
            uint64_t playerProbeFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_CurSPVisualInfo", 0);
            if (!playerProbeFn) playerProbeFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, ".cctor", 0);
            if (playerProbeFn) {
                uint32_t *insns = calloc(256, sizeof(uint32_t));
                if (insns && FFProcMemReadRetry(playerProbeFn, insns, 256 * sizeof(uint32_t))) {
                    uint64_t regSlot[32] = {0};
                    for (int i = 0; i < 254; ++i) {
                        uint64_t tiSlot = 0;
                        uint32_t reg = 0;
                        if (FFDecodeADRPAdd(playerProbeFn + (uint64_t)i * 4ULL, insns[i], insns[i + 1], &tiSlot, &reg) &&
                            tiSlot >= mr.dataStart && reg < 31) {
                            regSlot[reg] = tiSlot;
                        }
                        uint32_t ins = insns[i];
                        if ((ins & 0xffc00000U) == 0xf9400000U) {
                            uint32_t rd = ins & 0x1fU;
                            uint32_t rn = (ins >> 5) & 0x1fU;
                            uint32_t imm = ((ins >> 10) & 0xfffU) * 8U;
                            if (imm == 0 && rd < 31 && rn < 31 && regSlot[rn] >= mr.dataStart) {
                                regSlot[rd] = regSlot[rn];
                            } else if (imm == outOffsets->il2cppClassStaticFieldsOffset &&
                                       rn < 31 && regSlot[rn] >= mr.dataStart) {
                                uint64_t candRVA = regSlot[rn] - mr.ufBase;
                                if (FFVerifyInitializedTypeInfoName(mr.ufBase, candRVA,
                                                                    outOffsets->il2cppClassNameOffset,
                                                                    "Player")) {
                                    resolvedPlayerRVA = candRVA;
                                    outOffsets->playerTypeInfoRVA = candRVA;
                                    FFLog(logger, @"Dynamic Player_TypeInfo RVA = %#llx", outOffsets->playerTypeInfoRVA);
                                }
                                break;
                            }
                        }
                    }
                }
                free(insns);
            }
        }

        if (matchGameTid != UINT32_MAX) {
            uint32_t matchTypeIdx = UINT32_MAX;
            uint32_t fMatch = FFFindFieldOffsetInType(&ctx, matchGameTid, "m_Match", &matchTypeIdx);
            if (fMatch != UINT32_MAX) outOffsets->matchGameMatchOffset = fMatch;
            uint32_t fCam = FFFindFieldOffsetInType(&ctx, matchGameTid, "m_CameraControllerManager", NULL);
            if (fCam != UINT32_MAX) outOffsets->matchGameCamControllerOffset = fCam;
            uint32_t fRep = FFFindFieldOffsetInType(&ctx, matchGameTid, "m_ReplicationEntitis", NULL);
            if (fRep != UINT32_MAX) outOffsets->matchGameReplicationEntitiesOffset = fRep;

            if (playerTid != UINT32_MAX) {
                uint32_t matchTid = (matchTypeIdx != UINT32_MAX)
                    ? FFResolveTypeDefIndexFromIl2CppType(&ctx, matchTypeIdx) : UINT32_MAX;
                if (matchTid == UINT32_MAX) {
                    uint32_t altTypeIdx = FFFindACMethodReturnTypeIdx(&ctx, matchGameTid, "GetMatch", 0);
                    if (altTypeIdx != UINT32_MAX) {
                        matchTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, altTypeIdx);
                    }
                }
                if (matchTid == UINT32_MAX && facadeTid != UINT32_MAX) {
                    uint32_t curMatchTypeIdx = FFFindACMethodReturnTypeIdx(&ctx, facadeTid, "CurrentMatch", 0);
                    if (curMatchTypeIdx != UINT32_MAX) {
                        matchTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, curMatchTypeIdx);
                    }
                }
                if (matchTid == UINT32_MAX) {
                    matchTid = FFFindTypeDef(&ctx, "COW.GamePlay", "HGLGCJPLLHH");
                }
                if (matchTid == UINT32_MAX) {
                    uint32_t cjTypeIdx = UINT32_MAX;
                    (void)FFFindFieldOffsetInType(&ctx, playerTid, "CJDMAPAFPGE", &cjTypeIdx);
                    if (cjTypeIdx != UINT32_MAX) {
                        matchTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, cjTypeIdx);
                    }
                }
                if (matchTid != UINT32_MAX) {
                    matchColsDiscovered = FFDiscoverMatchPlayerCollections(&ctx, matchTid, playerTid, outOffsets);
                }
                if (!matchColsDiscovered) {
                    uint32_t concreteMatchTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "HNKBFICMINM");
                    if (concreteMatchTid != UINT32_MAX && concreteMatchTid != matchTid) {
                        if (FFDiscoverMatchPlayerCollections(&ctx, concreteMatchTid, playerTid, outOffsets)) {
                            matchTid = concreteMatchTid;
                            matchColsDiscovered = YES;
                        }
                    }
                }
                if (matchTid != UINT32_MAX) {
                    FFLog(logger, @"Dynamic Match[%u]: dicts=%u lists=%u sets=%u local=%#x cols=%d",
                          matchTid, outOffsets->matchPlayerDictCount,
                          outOffsets->matchPlayerListCount, outOffsets->matchPlayerHashSetCount,
                          outOffsets->matchLocalPlayerOffset, matchColsDiscovered ? 1 : 0);
                } else {
                    FFLog(logger, @"Dynamic Match TypeDef unresolved: matchGame=%u matchTypeIdx=%u typesTable=%#llx",
                          matchGameTid, matchTypeIdx, ctx.typesTable);
                }
            } else {
                FFLog(logger, @"Dynamic Match unresolved: matchGame=%u matchTypeIdx=%u playerTid=%u",
                      matchGameTid, matchTypeIdx, playerTid);
            }
        }

        if (repTid != UINT32_MAX) {
            uint32_t f = FFFindFieldOffsetInType(&ctx, repTid, "m_PRIDataPool", NULL);
            if (f != UINT32_MAX) outOffsets->playerPRIDataPoolOffset = f;
        }
        if (repPoolTid != UINT32_MAX) {
            uint32_t f = FFFindFieldOffsetInType(&ctx, repPoolTid, "m_Datas", NULL);
            if (f != UINT32_MAX) outOffsets->priDataPoolDatasOffset = f;
        }
        if (repDataTid != UINT32_MAX) {
            uint32_t f = FFFindFieldOffsetInType(&ctx, repDataTid, "Value", NULL);
            if (f != UINT32_MAX) outOffsets->priDataValueOffset = f;
        }
        if (tfNodeTid != UINT32_MAX) {
            uint32_t f = FFFindFieldOffsetInType(&ctx, tfNodeTid, "<transform>k__BackingField", NULL);
            if (f != UINT32_MAX) outOffsets->transformNodeTransformOffset = f;
        }
        if (followCamTid != UINT32_MAX) {
            uint32_t fBack = FFFindFieldOffsetInType(&ctx, followCamTid, "BackOffset", NULL);
            if (fBack != UINT32_MAX) outOffsets->followCamBackOffset = fBack;
            uint32_t f = FFFindFieldOffsetInType(&ctx, followCamTid, "FOVOffset", NULL);
            if (f != UINT32_MAX) outOffsets->followCamFOVOffset = f;
            uint32_t fUpd = FFFindFieldOffsetInType(&ctx, followCamTid, "NeedUpdate", NULL);
            if (fUpd != UINT32_MAX) outOffsets->followCamNeedUpdateOffset = fUpd;
            uint32_t fLerp = FFFindFieldOffsetInType(&ctx, followCamTid, "HKBGBGIOIAD", NULL);
            if (fLerp != UINT32_MAX) outOffsets->followCamFovLerpOffset = fLerp;
        }
        if (fovLerpTid != UINT32_MAX) {
            uint32_t fAct = FFFindFieldOffsetInType(&ctx, fovLerpTid, "<GIHMIMMPMDH>k__BackingField", NULL);
            if (fAct != UINT32_MAX) outOffsets->fovLerpActiveOffset = fAct;
            uint32_t fCur = FFFindFieldOffsetInType(&ctx, fovLerpTid, "KJAFMHPIDOG", NULL);
            if (fCur != UINT32_MAX) outOffsets->fovLerpCurOffset = fCur;
            uint32_t fDst = FFFindFieldOffsetInType(&ctx, fovLerpTid, "KGLHHOMMBMB", NULL);
            if (fDst != UINT32_MAX) outOffsets->fovLerpDestOffset = fDst;
            uint32_t fSpd = FFFindFieldOffsetInType(&ctx, fovLerpTid, "NFNAGJIDDHD", NULL);
            if (fSpd != UINT32_MAX) outOffsets->fovLerpSpeedOffset = fSpd;
        }
        if (playerTid != UINT32_MAX) {
            uint32_t fMainCam = FFFindFieldOffsetInType(&ctx, playerTid, "MainCameraTransform", NULL);
            if (fMainCam != UINT32_MAX) outOffsets->playerMainCamTransformOffset = fMainCam;
            uint32_t fNextFire = FFFindFieldOffsetInType(&ctx, playerTid, "NextFireActionFromAuxButton", NULL);
            if (fNextFire != UINT32_MAX) {
                outOffsets->playerAimRotationOffset = (fNextFire + 4U) & ~3U;
                outOffsets->playerAuxAimRotOffset = outOffsets->playerAimRotationOffset + 0x1cU;
            }
            uint32_t fPrevAim = FFFindFieldOffsetInType(&ctx, playerTid, "CNPEIKPCKFO", NULL);
            uint32_t fCurAim = FFFindFieldOffsetInType(&ctx, playerTid, "m_CurrentAimRotation", NULL);
            uint32_t fDstAim = FFFindFieldOffsetInType(&ctx, playerTid, "AMEGBCAGNAJ", NULL);
            if (fCurAim != UINT32_MAX) {
                outOffsets->playerCurrentAimRotOffset = fCurAim;
                outOffsets->playerPrevAimRotOffset = (fPrevAim != UINT32_MAX) ? fPrevAim : (fCurAim - 0x10U);
                outOffsets->playerTargetAimRotOffset = (fDstAim != UINT32_MAX) ? fDstAim : (fCurAim + 0x10U);
            }
            uint32_t fTs = FFFindFieldOffsetInType(&ctx, playerTid, "BIOKCGLKKMK", NULL);
            if (fTs != UINT32_MAX) outOffsets->playerAimLerpTimestampOffset = fTs;
            uint32_t fFlg = FFFindFieldOffsetInType(&ctx, playerTid, "OBAEKFJCADP", NULL);
            if (fFlg != UINT32_MAX) outOffsets->playerAimLerpFlagOffset = fFlg;
            uint32_t fAv = FFFindFieldOffsetInType(&ctx, playerTid, "BOMCDKLAAPD", NULL);
            if (fAv != UINT32_MAX) outOffsets->playerAvatarManagerOffset = fAv;
            uint64_t avFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_AvatarMag", 0);
            uint32_t avOff = FFExtractGetterFieldOffset(avFn, NO, YES);
            if (avOff >= 0x100 && avOff < 0x3800) outOffsets->playerAvatarManagerOffset = avOff;

            uint32_t fFireT = FFFindFieldOffsetInType(&ctx, playerTid, "LastFireBtnDownTime", NULL);
            if (fFireT != UINT32_MAX) outOffsets->playerLastFireTimeOffset = fFireT;

            uint32_t fEnableCtrl = FFFindFieldOffsetInType(&ctx, playerTid, "EnableUserControl", NULL);
            if (fEnableCtrl != UINT32_MAX) outOffsets->playerEnableUserControlOffset = fEnableCtrl;

            uint32_t fClientBot = FFFindFieldOffsetInType(&ctx, playerTid, "IsClientBot", NULL);
            if (fClientBot != UINT32_MAX) outOffsets->playerIsClientBotOffset = fClientBot;
            uint64_t samoFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_IsSamoAI", 0);
            uint32_t samoOff = FFExtractGetterFieldOffset(samoFn, YES, NO);
            if (samoOff) outOffsets->playerIsSamoAIOffset = samoOff;
            uint64_t hangFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_IsHangUpBotAgent", 0);
            uint32_t hangOff = FFExtractGetterFieldOffset(hangFn, YES, NO);
            if (hangOff) outOffsets->playerIsHangUpBotOffset = hangOff;

            uint32_t fFrozenKD = FFFindFieldOffsetInType(&ctx, playerTid, "IsFrozenKnockDown", NULL);
            if (fFrozenKD != UINT32_MAX) outOffsets->playerFrozenKnockDownOffset = fFrozenKD;
            uint32_t fBleedGS = FFFindFieldOffsetInType(&ctx, playerTid, "IsKnockDownBleedingFromGS", NULL);
            if (fBleedGS != UINT32_MAX) outOffsets->playerKnockDownBleedGSOffset = fBleedGS;

            uint64_t auxAimFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_IsAuxAiming", 0);
            uint32_t auxAimOff = FFExtractGetterFieldOffset(auxAimFn, YES, NO);
            if (auxAimOff) outOffsets->playerIsAuxAimingOffset = auxAimOff;

            uint64_t headTfFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "GetHeadTF", 0);
            uint32_t headTfOff = FFExtractGetterFieldOffset(headTfFn, NO, YES);
            if (headTfOff >= 0x100 && headTfOff < 0x3800) outOffsets->playerHeadTFOffset = headTfOff;

            uint64_t userIdFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_UserID", 0);
            uint32_t userIdOff = FFExtractGetterFieldOffset(userIdFn, NO, YES);
            if (userIdOff >= 0x100 && userIdOff < 0x1000) outOffsets->playerUserIDOffset = userIdOff;

            uint64_t isDieFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_IsDieing", 0);
            uint32_t phsxOff = FFExtractGetterFieldOffset(isDieFn, NO, YES);
            if (phsxOff >= 0x1000 && phsxOff < 0x3800) outOffsets->playerPhsxDataOffset = phsxOff;

            // Resolve inline PlayerID team-byte offset right after unobfuscated `IsCadet` (+0x478 -> +0x480+8 = +0x488)
            uint32_t fCadet = FFFindFieldOffsetInType(&ctx, playerTid, "IsCadet", NULL);
            if (fCadet != UINT32_MAX) {
                uint32_t pu[24] = {0};
                if (FFReadTypeDef(&ctx, playerTid, pu)) {
                    uint32_t fStart = pu[8], fCnt = pu[17] & 0xffffU;
                    uint64_t foArr = 0;
                    if (fStart != 0xffffffffU && fCnt > 0 &&
                        FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)playerTid * 8ULL, &foArr) && foArr) {
                        for (uint32_t k = 0; k < fCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFReadFieldDef(&ctx, fStart + k, f)) break;
                            uint32_t foff = 0;
                            if (!FFProcReadU32Retry(foArr + (uint64_t)k * 4ULL, &foff)) continue;
                            if (foff <= fCadet || foff > fCadet + 0x20U) continue;
                            uint32_t tt = 0, subTid = UINT32_MAX;
                            if (FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid) && tt == 17 && subTid != UINT32_MAX) {
                                uint32_t su[24] = {0};
                                if (FFReadTypeDef(&ctx, subTid, su)) {
                                    uint32_t sfStart = su[8], sfCnt = su[17] & 0xffffU;
                                    uint64_t sfoArr = 0;
                                    if (sfStart != 0xffffffffU && sfCnt > 0 &&
                                        FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)subTid * 8ULL, &sfoArr) && sfoArr) {
                                        for (uint32_t sk = 0; sk < sfCnt; ++sk) {
                                            uint32_t sf[3] = {0};
                                            if (!FFReadFieldDef(&ctx, sfStart + sk, sf)) break;
                                            uint32_t stt = 0, sfo = 0;
                                            if (FFProcReadU32Retry(sfoArr + (uint64_t)sk * 4ULL, &sfo) &&
                                                FFReadIl2CppTypeInfo(&ctx, sf[1], &stt, NULL) && stt == 5 && sfo >= 0x10U) {
                                                outOffsets->playerTeamByteOffset = foff + (sfo - 0x10U);
                                                break;
                                            }
                                        }
                                    }
                                }
                                break;
                            }
                        }
                    }
                }
            }

            uint64_t uchFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "GetUserControlHandler", 0);
            uint32_t uchOff = FFExtractGetterFieldOffset(uchFn, NO, YES);
            if (uchOff) outOffsets->playerUserControlHandlerOffset = uchOff;

            uint32_t weaponTypeIdx = UINT32_MAX;
            uint32_t fSightWpn = FFFindFieldOffsetInType(&ctx, playerTid, "ActiveUISightingWeapon", &weaponTypeIdx);
            if (fSightWpn != UINT32_MAX) outOffsets->playerActiveUISightingWeaponOffset = fSightWpn;

            uint64_t itemFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "GetItemOnHand", 0);
            uint32_t itemMgrOff = FFExtractGetterFieldOffset(itemFn, NO, YES);
            if (itemMgrOff >= 0x100 && itemMgrOff < 0x3800) outOffsets->playerItemMgrOffset = itemMgrOff;
            if (itemFn) {
                // Follow tail branch `b MGOBLEFPFMI` inside GetItemOnHand to decode flag/main/alt offsets
                uint32_t insns[64] = {0};
                if (FFProcMemReadRetry(itemFn, insns, sizeof(insns))) {
                    uint64_t innerItemFn = 0;
                    for (int i = 0; i < 64; ++i) {
                        uint64_t tgt = 0;
                        if ((insns[i] & 0xfc000000U) == 0x14000000U &&
                            FFDecodeBL(itemFn + (uint64_t)i * 4ULL, insns[i], &tgt)) {
                            int32_t imm26 = (int32_t)(insns[i] & 0x03ffffffU);
                            if (imm26 & 0x02000000) imm26 -= 0x04000000;
                            if (imm26 >= 64 || imm26 < 0) {
                                innerItemFn = tgt;
                                break;
                            }
                        }
                    }
                    if (innerItemFn) {
                        uint32_t iIns[128] = {0};
                        uint32_t iCnt = 0;
                        if (FFProcMemReadRetry(innerItemFn, iIns, 64 * sizeof(uint32_t))) {
                            iCnt = 64;
                            if (FFProcMemReadRetry(innerItemFn + 64 * sizeof(uint32_t), iIns + 64, 64 * sizeof(uint32_t))) {
                                iCnt = 128;
                            }
                            uint32_t flagReg = 31;
                            int brTgt = -1;
                            BOOL brJumpsToMain = NO; // YES for cbz/tbz (flag==0 -> branch target)
                            for (uint32_t i = 0; i + 1 < iCnt; ++i) {
                                uint32_t w = iIns[i];
                                if ((w & 0xffc00000U) == 0x39400000U) { // ldrb wT, [xN, #bOff]
                                    uint32_t bOff = (w >> 10) & 0xfffU;
                                    if (bOff >= 0x80 && bOff < 0x400) {
                                        outOffsets->itemMgrUseAltFlagOffset = bOff;
                                        flagReg = w & 0x1fU;
                                    }
                                }
                                if (brTgt < 0 && flagReg < 31U) {
                                    if ((w & 0x7e000000U) == 0x34000000U && (w & 0x1fU) == flagReg) { // cbz/cbnz
                                        int32_t imm19 = (int32_t)((w >> 5) & 0x7ffffU);
                                        if (imm19 & 0x40000) imm19 -= 0x80000;
                                        if (imm19 > 0 && (i + (uint32_t)imm19) < iCnt) {
                                            brTgt = (int)i + imm19;
                                            brJumpsToMain = ((w & 0x01000000U) == 0U);
                                        }
                                    } else if ((w & 0x7e000000U) == 0x36000000U && (w & 0x1fU) == flagReg) { // tbz/tbnz
                                        int32_t imm14 = (int32_t)((w >> 5) & 0x3fffU);
                                        if (imm14 & 0x2000) imm14 -= 0x4000;
                                        if (imm14 > 0 && (i + (uint32_t)imm14) < iCnt) {
                                            brTgt = (int)i + imm14;
                                            brJumpsToMain = ((w & 0x01000000U) == 0U);
                                        }
                                    }
                                }
                            }
                            uint32_t mainOff = 0, altOff = 0;
                            if (brTgt > 0) {
                                for (uint32_t i = 0; i + 1 < iCnt; ++i) {
                                    uint32_t w = iIns[i];
                                    if ((w & 0xffc00000U) == 0xf9400000U && ((w >> 5) & 0x1fU) != 31U) {
                                        BOOL nearRet = NO;
                                        for (uint32_t rk = 1; rk <= 12 && (i + rk) < iCnt; ++rk) {
                                            if (iIns[i + rk] == 0xd65f03c0U) { nearRet = YES; break; }
                                        }
                                        if (nearRet) {
                                            uint32_t pOff = ((w >> 10) & 0xfffU) * 8U;
                                            if (pOff >= 0x40 && pOff < 0x200) {
                                                BOOL isMainPath = ((int)i >= brTgt) ? brJumpsToMain : !brJumpsToMain;
                                                if (isMainPath && !mainOff) mainOff = pOff;
                                                else if (!isMainPath && !altOff) altOff = pOff;
                                            }
                                        }
                                    }
                                }
                            }
                            if (mainOff && altOff && mainOff != altOff) {
                                outOffsets->itemMgrMainItemOffset = mainOff;
                                outOffsets->itemMgrAltItemOffset = altOff;
                            }
                        }
                    }
                }
            }

            uint32_t actWpnOff = FFFindFieldOffsetInType(&ctx, playerTid, "CEMHJOIHAHH", NULL);
            if (actWpnOff != UINT32_MAX && actWpnOff >= 0x100 && actWpnOff < 0x3800) {
                outOffsets->playerActiveWeaponOffset = actWpnOff;
            }
            if (outOffsets->playerActiveWeaponOffset == 0) {
                uint64_t actWpnFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "GetActiveWeapon", 0);
                uint32_t actOff = FFExtractGetterFieldOffset(actWpnFn, NO, YES);
                if (actOff >= 0x100 && actOff < 0x3800) {
                    outOffsets->playerActiveWeaponOffset = actOff;
                }
            }

            uint64_t wpnOnHandFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "GetWeaponOnHand", 0);
            if (wpnOnHandFn) {
                uint32_t wIns[96] = {0};
                uint32_t wCnt = FFReadReloadProbeInsns(wpnOnHandFn, wIns, 96U, NULL);
                if (wCnt > 0) {
                    uint64_t regSlot[32] = {0}, regClsSlot[32] = {0};
                    for (uint32_t wi = 0; wi + 1 < wCnt; ++wi) {
                        uint32_t wiCur = wIns[wi];
                        uint64_t tiSlot = 0;
                        uint32_t reg = 0;
                        if (FFDecodeADRPAdd(wpnOnHandFn + (uint64_t)wi * 4ULL, wiCur, wIns[wi + 1], &tiSlot, &reg) &&
                            tiSlot >= mr.dataStart && reg < 31) {
                            regSlot[reg] = tiSlot;
                            regClsSlot[reg] = 0;
                        }
                        if ((wiCur & 0xfc000000U) == 0x94000000U) {
                            for (int r = 0; r <= 17; ++r) { regSlot[r] = 0; regClsSlot[r] = 0; }
                        }
                        if ((wiCur & 0xffc00000U) == 0xf9400000U) {
                            uint32_t rd = wiCur & 0x1fU, rn = (wiCur >> 5) & 0x1fU;
                            uint32_t imm = ((wiCur >> 10) & 0xfffU) * 8U;
                            if (imm == 0 && rd < 31 && rn < 31 && regSlot[rn] >= mr.dataStart) {
                                regClsSlot[rd] = regSlot[rn];
                            }
                        }
                        if ((wiCur & 0xffc00000U) == 0x39400000U && ((wiCur >> 10) & 0xfffU) == 0x130U) {
                            uint32_t clsReg = (wiCur >> 5) & 0x1fU;
                            if (clsReg < 31 && regClsSlot[clsReg] >= mr.dataStart) {
                                uint64_t candRVA = regClsSlot[clsReg] - mr.ufBase;
                                if (candRVA != outOffsets->playerTypeInfoRVA &&
                                    candRVA != outOffsets->gameFacadeTypeInfoRVA &&
                                    FFVerifyInitializedTypeInfoName(mr.ufBase, candRVA,
                                                                        outOffsets->il2cppClassNameOffset,
                                                                        "LLKBKJNHFAO")) {
                                    outOffsets->weaponTypeInfoRVA = candRVA;
                                    break;
                                }
                            }
                        }
                    }
                }
            }

            uint64_t sightRotFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "GetSightCameraRot", 0);
            uint32_t sightRotOff = FFExtractGetterFieldOffset(sightRotFn, NO, YES);
            if (sightRotOff >= 0x100 && sightRotOff < 0x3800) {
                outOffsets->playerSightCameraRotOffset = sightRotOff;
                // Locate GBLBPEIBBFE layout dynamically from the Player field at sightRotOff
                uint32_t pu[24] = {0};
                if (FFReadTypeDef(&ctx, playerTid, pu)) {
                    uint32_t fStart = pu[8], fCnt = pu[17] & 0xffffU;
                    uint64_t foArr = 0;
                    if (fStart != 0xffffffffU && fCnt > 0 &&
                        FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)playerTid * 8ULL, &foArr) && foArr) {
                        for (uint32_t k = 0; k < fCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFReadFieldDef(&ctx, fStart + k, f)) break;
                            uint32_t pfo = 0;
                            if (FFProcReadU32Retry(foArr + (uint64_t)k * 4ULL, &pfo) && pfo == sightRotOff) {
                                uint32_t gblbTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, f[1]);
                                if (gblbTid != UINT32_MAX) {
                                    uint32_t gu[24] = {0};
                                    if (FFReadTypeDef(&ctx, gblbTid, gu)) {
                                        uint32_t gfStart = gu[8], gfCnt = gu[17] & 0xffffU;
                                        uint64_t gfoArr = 0;
                                        uint32_t boolOffs[4] = {0}, boolCnt = 0;
                                        uint32_t floatOffs[6] = {0}, floatCnt = 0;
                                        uint32_t vecOff = 0;
                                        if (gfStart != 0xffffffffU && gfCnt > 0 &&
                                            FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)gblbTid * 8ULL, &gfoArr) && gfoArr) {
                                            for (uint32_t gk = 0; gk < gfCnt; ++gk) {
                                                uint32_t gf[3] = {0};
                                                if (!FFReadFieldDef(&ctx, gfStart + gk, gf)) break;
                                                uint32_t gfo = 0;
                                                if (!FFProcReadU32Retry(gfoArr + (uint64_t)gk * 4ULL, &gfo)) continue;
                                                uint32_t gtt = 0, gSubTid = UINT32_MAX;
                                                if (!FFReadIl2CppTypeInfo(&ctx, gf[1], &gtt, &gSubTid)) continue;
                                                if (gtt == 2 && boolCnt < 4) boolOffs[boolCnt++] = gfo;
                                                else if (gtt == 12 && floatCnt < 6) floatOffs[floatCnt++] = gfo;
                                                else if (gtt == 17 && !vecOff && gfo >= 0x12 && gfo <= 0x20) vecOff = gfo;
                                            }
                                            if (boolCnt >= 2) {
                                                outOffsets->gblbSightFlagOffset = boolOffs[0];
                                                outOffsets->gblbHipFlagOffset = boolOffs[1];
                                            }
                                            if (vecOff) outOffsets->gblbTargetPosOffset = vecOff;
                                            if (floatCnt >= 3) {
                                                outOffsets->gblbDurationOffset = floatOffs[floatCnt - 2];
                                                outOffsets->gblbElapsedOffset = floatOffs[floatCnt - 1];
                                            }
                                        }
                                    }
                                }
                                break;
                            }
                        }
                    }
                }
            }

            if (weaponTypeIdx != UINT32_MAX) {
                uint32_t sightWeaponTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, weaponTypeIdx);
                if (sightWeaponTid != UINT32_MAX) {
                    uint32_t wu[24] = {0};
                    if (FFReadTypeDef(&ctx, sightWeaponTid, wu)) {
                        uint32_t wfStart = wu[8], wfCnt = wu[17] & 0xffffU;
                        uint64_t wfoArr = 0;
                        if (wfStart != 0xffffffffU && wfCnt > 0 &&
                            FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)sightWeaponTid * 8ULL, &wfoArr) && wfoArr) {
                            uint32_t fOffs[512] = {0};
                            uint32_t fTypes[512] = {0};
                            uint32_t fTT[512] = {0};
                            uint32_t nF = MIN(wfCnt, (uint32_t)512);
                            for (uint32_t wk = 0; wk < nF; ++wk) {
                                uint32_t wf[3] = {0};
                                if (!FFReadFieldDef(&ctx, wfStart + wk, wf)) {
                                    nF = wk;
                                    break;
                                }
                                uint32_t wfo = 0;
                                FFProcReadU32Retry(wfoArr + (uint64_t)wk * 4ULL, &wfo);
                                fOffs[wk] = wfo;
                                fTypes[wk] = wf[1];
                                uint32_t wtt = 0, wSubTid = UINT32_MAX;
                                FFReadIl2CppTypeInfo(&ctx, wf[1], &wtt, &wSubTid);
                                fTT[wk] = wtt;

                                // Identify weapon action-state controller (`BOCJHNFAEKF`) via back-ptr to weaponTid + bool at +0x20
                                if (wSubTid != UINT32_MAX && fOffs[wk] >= 0x40 && fOffs[wk] <= 0x120) {
                                    uint32_t su[24] = {0};
                                    if (FFReadTypeDef(&ctx, wSubTid, su)) {
                                        uint32_t sfStart = su[8], sfCnt = su[17] & 0xffffU;
                                        uint64_t sfoArr = 0;
                                        if (sfStart != 0xffffffffU && sfCnt >= 4 && sfCnt <= 10 &&
                                            FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)wSubTid * 8ULL, &sfoArr) && sfoArr) {
                                            uint32_t boolOff = 0;
                                            BOOL hasSelfBackPtr = NO;
                                            for (uint32_t sk = 0; sk < sfCnt; ++sk) {
                                                uint32_t sf[3] = {0};
                                                if (!FFReadFieldDef(&ctx, sfStart + sk, sf)) break;
                                                uint32_t sfo = 0;
                                                if (!FFProcReadU32Retry(sfoArr + (uint64_t)sk * 4ULL, &sfo)) continue;
                                                uint32_t stt = 0, backTid = UINT32_MAX;
                                                if (FFReadIl2CppTypeInfo(&ctx, sf[1], &stt, &backTid)) {
                                                    if (stt == 2 && sfo >= 0x18 && sfo <= 0x30) boolOff = sfo;
                                                    if (backTid == sightWeaponTid && sfo >= 0x20) hasSelfBackPtr = YES;
                                                }
                                            }
                                            if (boolOff && hasSelfBackPtr) {
                                                outOffsets->weaponStateMgrOffset = fOffs[wk];
                                                outOffsets->weaponStateCurFiringOffset = boolOff;
                                            }
                                        }
                                    }
                                }
                            }
                            // Intentionally keep weaponIsSightingOffset = 0 (MEADKNHDOII at +0x748 is trace enable, NOT ADS scope)
                            outOffsets->weaponIsSightingOffset = 0;
                        }
                    }
                }
            }
        }
        if (camBaseTid != UINT32_MAX) {
            uint64_t cachedTfFn = FFFindACMethodAddr(&ctx, mr.ufBase, camBaseTid, "get_CachedCameraTransfrom", 0);
            uint32_t cachedTfOff = FFExtractGetterFieldOffset(cachedTfFn, NO, YES);
            if (cachedTfOff) outOffsets->camControllerCachedTransformOffset = cachedTfOff;
            uint32_t camBaseU[24] = {0};
            if (FFReadTypeDef(&ctx, camBaseTid, camBaseU)) {
                uint32_t cbfStart = camBaseU[8], cbfCnt = camBaseU[17] & 0xffffU;
                uint64_t cbfoArr = 0;
                if (cbfStart != 0xffffffffU && cbfCnt > 0 &&
                    FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)camBaseTid * 8ULL, &cbfoArr) && cbfoArr) {
                    uint32_t nnbTid = FFFindTypeDef(&ctx, "COW.GamePlay", "NNBIBGIFEJP");
                    uint32_t ojoTid = FFFindTypeDef(&ctx, "COW.GamePlay", "OJONAJONOAI");
                    for (uint32_t k = 0; k < cbfCnt; ++k) {
                        uint32_t f[3] = {0};
                        if (!FFReadFieldDef(&ctx, cbfStart + k, f)) break;
                        uint32_t foff = 0;
                        if (!FFProcReadU32Retry(cbfoArr + (uint64_t)k * 4ULL, &foff)) continue;
                        uint32_t tt = 0, subTid = UINT32_MAX;
                        if (FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid) && tt == 18 && foff >= 0x20 && foff <= 0x100) {
                            if (nnbTid != UINT32_MAX && subTid == nnbTid) outOffsets->camBaseSpringRecoilOffset = foff;
                            if (ojoTid != UINT32_MAX && subTid == ojoTid) outOffsets->camBaseShakeCtrlOffset = foff;
                        }
                    }
                }
            }
        }
        if (uchTid != UINT32_MAX) {
            uint32_t fRaw = FFFindFieldOffsetInType(&ctx, uchTid, "m_RawDataCache", NULL);
            if (fRaw != UINT32_MAX) outOffsets->uchRawDataCacheOffset = fRaw;
            uint32_t fBtns = FFFindFieldOffsetInType(&ctx, uchTid, "m_CachedButtons", NULL);
            if (fBtns != UINT32_MAX) outOffsets->uchCachedButtonsOffset = fBtns;
        }
        if (vbTid != UINT32_MAX) {
            uint32_t fLPF = FFFindFieldOffsetInType(&ctx, vbTid, "m_LastPressedFrame", NULL);
            if (fLPF != UINT32_MAX) outOffsets->vbLastPressedFrameOffset = fLPF;
            uint32_t fRF = FFFindFieldOffsetInType(&ctx, vbTid, "m_ReleasedFrame", NULL);
            if (fRF != UINT32_MAX) outOffsets->vbReleasedFrameOffset = fRF;
            uint32_t fPr = FFFindFieldOffsetInType(&ctx, vbTid, "m_Pressed", NULL);
            if (fPr != UINT32_MAX) outOffsets->vbPressedOffset = fPr;
        }
        if (avatarMgrTid != UINT32_MAX) {
            uint64_t setVisFn = FFFindACMethodAddr(&ctx, mr.ufBase, avatarMgrTid, "SetVisible", 2);
            if (setVisFn) {
                uint32_t *ins = calloc(320, sizeof(uint32_t));
                if (ins && FFProcMemReadRetry(setVisFn, ins, 320 * sizeof(uint32_t))) {
                    for (int i = 0; i + 2 < 320; ++i) {
                        uint32_t w = ins[i];
                        if ((w & 0xffc003e0U) == 0x39000260U) {
                            uint32_t off = (w >> 10) & 0xfffU;
                            if (off >= 0x180 && off < 0x400) outOffsets->avatarMgrVisibleOffset = off;
                        }
                        if (w == 0xf9400260U || (w & 0xffc003ffU) == 0xf9400260U) {
                            uint32_t off = ((w >> 10) & 0xfffU) * 8U;
                            if (off >= 0x100 && off < 0x1a0 && outOffsets->avatarMgrVisibleOffset) {
                                outOffsets->avatarMgrRendererDictOffset = off;
                                break;
                            }
                        }
                    }
                }
                free(ins);
            }
        }
        // Native UnityEngine.Renderer::get_isVisible field decoder
        {
            uint64_t renVisFn = FFFindICallNativeFn(&mr, "UnityEngine.Renderer::get_isVisible");
            if (renVisFn) {
                uint32_t ins[48] = {0};
                if (FFProcMemReadRetry(renVisFn, ins, sizeof(ins))) {
                    for (int i = 0; i + 1 < 48; ++i) {
                        // ldrb w8, [x0, #byteOff] + tbnz w8, #bit
                        if ((ins[i] & 0xffc003e0U) == 0x39400000U && (ins[i + 1] & 0x7f000000U) == 0x37000000U) {
                            uint32_t byteOff = (ins[i] >> 10) & 0xfffU;
                            uint32_t bit = (ins[i + 1] >> 19) & 0x1fU;
                            if (byteOff >= 0x80 && byteOff < 0x200 && bit < 8) {
                                outOffsets->rendererVisibleByteOffset = byteOff;
                                outOffsets->rendererVisibleBitMask = (uint8_t)(1U << bit);
                            }
                        }
                        // ldr w8, [x0, #handleOff] + cmn w8, #1 (adds w*, w8, #1 -> 0x3100051f)
                        if ((ins[i] & 0xffc003e0U) == 0xb9400000U && (ins[i + 1] & 0xfffffc1fU) == 0x3100041fU) {
                            uint32_t hOff = ((ins[i] >> 10) & 0xfffU) * 4U;
                            if (hOff >= 0x100 && hOff < 0x240) outOffsets->rendererSceneHandleOffset = hOff;
                        }
                    }
                }
            }
        }
        if (camCtrlTid != UINT32_MAX) {
            uint64_t getCam = FFFindACMethodAddr(&ctx, mr.ufBase, camCtrlTid, "get_GameCamera", 0);
            uint32_t off = FFExtractGetterFieldOffset(getCam, NO, YES);
            if (off) outOffsets->camControllerGameCameraOffset = off;

            uint64_t curCtrlFn = FFFindACMethodAddr(&ctx, mr.ufBase, camCtrlTid, "CurrentCameraController", 0);
            if (curCtrlFn) {
                uint32_t cIns[48] = {0};
                if (FFProcMemReadRetry(curCtrlFn, cIns, sizeof(cIns))) {
                    for (int i = 14; i < 47; ++i) {
                        uint32_t w = cIns[i];
                        if ((w & 0xffc003e0U) == 0xf9400260U) {
                            uint32_t lOff = ((w >> 10) & 0xfffU) * 8U;
                            if (lOff >= 0x20 && lOff < 0x80) outOffsets->camControllerListOffset = lOff;
                        }
                        if ((w & 0xffc003e0U) == 0xb9800260U) {
                            uint32_t iOff = ((w >> 10) & 0xfffU) * 4U;
                            if (iOff >= 0x20 && iOff < 0x80) outOffsets->camControllerTypeIndexOffset = iOff;
                        }
                    }
                }
            }
        }

        if (atkTid != UINT32_MAX) {
            uint64_t getDead = FFFindACMethodAddr(&ctx, mr.ufBase, atkTid, "get_IsDead", 0);
            uint32_t off = FFExtractGetterFieldOffset(getDead, YES, NO);
            if (off) outOffsets->attackableIsDeadOffset = off;
        }

        if (playerTid != UINT32_MAX) {
            uint32_t fOrig = FFFindFieldOffsetInType(&ctx, playerTid, "OriginalNickName", NULL);
            if (fOrig != UINT32_MAX && fOrig >= 0x10) {
                // NickName is resolved from get_NickName; fallback is fOrig - 8
                outOffsets->playerNickNameOffset = fOrig - 8;
            }
            uint64_t nickFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_NickName", 0);
            uint32_t nickOff = FFExtractGetterFieldOffset(nickFn, NO, YES);
            if (nickOff) outOffsets->playerNickNameOffset = nickOff;

            uint64_t teamFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_TeamIndex", 0);
            uint32_t teamOff = FFExtractGetterFieldOffset(teamFn, NO, NO);
            if (teamOff) outOffsets->playerTeamIndexOffset = teamOff;

            uint64_t deadFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_IsReallyDead", 0);
            uint32_t deadOff = FFExtractGetterFieldOffset(deadFn, YES, NO);
            if (deadOff) outOffsets->playerIsReallyDeadOffset = deadOff;

            uint64_t visFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "IsVisible", 0);
            uint32_t visOff = FFExtractGetterFieldOffset(visFn, NO, YES);
            if (visOff) outOffsets->playerIsVisibleFlagOffset = visOff;

            uint64_t localFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "IsLocalPlayer", 0);
            uint32_t localOff = FFExtractGetterFieldOffset(localFn, YES, NO);
            if (localOff) outOffsets->playerIsLocalFlagOffset = localOff;

            uint64_t fcamFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_MyFollowCamera", 0);
            uint32_t fcamOff = FFExtractGetterFieldOffset(fcamFn, NO, YES);
            if (!fcamOff && followCamTid != UINT32_MAX) {
                uint32_t fcByType = FFFindFieldOffsetByType(&ctx, playerTid, followCamTid, 0x100, 0x3800, 0);
                if (fcByType != UINT32_MAX) fcamOff = fcByType;
            }
            if (fcamOff) outOffsets->playerFollowCamOffset = fcamOff;

            uint64_t attrFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_Attributes", 0);
            uint32_t attrOff = FFExtractGetterFieldOffset(attrFn, NO, YES);
            if (attrOff >= 0x100 && attrOff < 0x3800) outOffsets->playerAttributesOffset = attrOff;

            uint32_t fAimAssist = FFFindFieldOffsetInType(&ctx, playerTid, "m_AimAssist", NULL);
            if (fAimAssist != UINT32_MAX && fAimAssist >= 0x100 && fAimAssist < 0x3800) {
                outOffsets->playerAimAssistOffset = fAimAssist;
            }
            uint32_t eAimTid = FFFindTypeDef(&ctx, "COW", "EAimAssist");
            if (eAimTid != UINT32_MAX) {
                uint32_t fEAim = FFFindFieldOffsetByType(&ctx, playerTid, eAimTid, 0x100, 0x3800, 0);
                if (fEAim != UINT32_MAX) outOffsets->playerEAimAssistOffset = fEAim;
            }
            uint32_t gblbTid = FFFindTypeDef(&ctx, "COW.GamePlay", "GBLBPEIBBFE");
            if (gblbTid != UINT32_MAX) {
                uint32_t fGblb = FFFindFieldOffsetByType(&ctx, playerTid, gblbTid, 0x100, 0x3800, 0);
                if (fGblb != UINT32_MAX) outOffsets->playerSightCameraRotOffset = fGblb;
            }
            uint64_t headColFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_HeadCollider", 0);
            uint32_t headColOff = FFExtractGetterFieldOffset(headColFn, NO, YES);
            if (headColOff >= 0x100 && headColOff < 0x3800) outOffsets->playerHeadColliderOffset = headColOff;

            uint64_t bjbcFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "BJBCOCDJBON", 6);
            if (bjbcFn) {
                uint32_t t1 = 0, t2 = 0;
                FFExtractPlayerRecoilTimerOffsets(bjbcFn, &t1, &t2);
                if (t1 >= 0x900 && t1 < 0x2200) outOffsets->playerRecoilTimer1Offset = t1;
                if (t2 >= 0x900 && t2 < 0x2200) outOffsets->playerRecoilTimer2Offset = t2;
            }

            uint32_t attrTid = FFFindTypeDef(&ctx, "COW.GamePlay", "PlayerAttributes");
            if (attrTid != UINT32_MAX) outOffsets->resolvedAttrTid = attrTid;
            uint64_t dbgFi1Fn = 0, dbgFi2Fn = 0, dbgScFn = 0;
            BOOL dbgFi1Read = NO, dbgScRead = NO;
            uint32_t dbgFi1Ins0 = 0, dbgScIns0 = 0;
            if (attrTid != UINT32_MAX) {
                uint32_t tmp[8] = {0};
                dbgFi1Fn = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "get_FireIntervalScale", 0);
                outOffsets->fnAttrFireInterval1 = dbgFi1Fn;
                dbgFi1Read = dbgFi1Fn ? FFProcMemReadRetry(dbgFi1Fn, &dbgFi1Ins0, sizeof(dbgFi1Ins0)) : NO;
                int nFi1 = FFExtractMethodFloatOffsetsFollowTail(dbgFi1Fn, tmp, 8);
                for (int i = 0; i < nFi1; ++i) {
                    if (FFIsTypeFieldWithTType(&ctx, attrTid, tmp[i], 0x0cU)) {
                        if (!outOffsets->attrFireIntervalScaleOffset) outOffsets->attrFireIntervalScaleOffset = tmp[i];
                        FFAddUniqueTuningOff(outOffsets->attrFireIntervalOffsets, &outOffsets->attrFireIntervalCount, tmp[i]);
                    }
                }
                uint64_t fi1SetFn = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "set_FireIntervalScale", 1);
                outOffsets->fnAttrFireInterval1Set = fi1SetFn;
                int nFi1s = FFExtractMethodFloatOffsetsFollowTail(fi1SetFn, tmp, 8);
                for (int i = 0; i < nFi1s; ++i) {
                    if (FFIsTypeFieldWithTType(&ctx, attrTid, tmp[i], 0x0cU)) {
                        if (!outOffsets->attrFireIntervalScaleOffset) outOffsets->attrFireIntervalScaleOffset = tmp[i];
                        FFAddUniqueTuningOff(outOffsets->attrFireIntervalOffsets, &outOffsets->attrFireIntervalCount, tmp[i]);
                    }
                }
                dbgFi2Fn = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "get_FireIntervalScaleTwo", 0);
                outOffsets->fnAttrFireInterval2 = dbgFi2Fn;
                int nFi2 = FFExtractMethodFloatOffsetsFollowTail(dbgFi2Fn, tmp, 8);
                for (int i = 0; i < nFi2; ++i) {
                    if (FFIsTypeFieldWithTType(&ctx, attrTid, tmp[i], 0x0cU)) {
                        if (!outOffsets->attrFireIntervalScaleTwoOffset) outOffsets->attrFireIntervalScaleTwoOffset = tmp[i];
                        FFAddUniqueTuningOff(outOffsets->attrFireIntervalOffsets, &outOffsets->attrFireIntervalCount, tmp[i]);
                    }
                }
                uint64_t fiSkFn = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "get_FireIntervalScaleSkill", 0);
                outOffsets->fnAttrFireIntervalSkill = fiSkFn;
                int nFiSk = FFExtractMethodFloatOffsetsFollowTail(fiSkFn, tmp, 8);
                for (int i = 0; i < nFiSk; ++i) {
                    if (FFIsTypeFieldWithTType(&ctx, attrTid, tmp[i], 0x0cU)) {
                        FFAddUniqueTuningOff(outOffsets->attrFireIntervalOffsets, &outOffsets->attrFireIntervalCount, tmp[i]);
                    }
                }
                dbgScFn = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "GetScatterRate", 0);
                outOffsets->fnAttrScatterRate = dbgScFn;
                dbgScRead = dbgScFn ? FFProcMemReadRetry(dbgScFn, &dbgScIns0, sizeof(dbgScIns0)) : NO;
                int nSc = FFExtractMethodFloatOffsetsFollowTail(dbgScFn, tmp, 8);
                for (int i = 0; i < nSc; ++i) {
                    if (FFIsTypeFieldWithTType(&ctx, attrTid, tmp[i], 0x0cU)) {
                        if (!outOffsets->attrScatterRateOffset) outOffsets->attrScatterRateOffset = tmp[i];
                        FFAddUniqueTuningOff(outOffsets->attrScatterOffsets, &outOffsets->attrScatterCount, tmp[i]);
                    }
                }
                static const char *const kFiNeedles[] = {"fireinterval", "firerate", "shootspeed", "intervalscale", "firespeed"};
                static const char *const kScNeedles[] = {"scatter", "spread", "accuracy", "deviation", "bloom"};
                static const char *const kRcNeedles[] = {"recoil", "kick", "shake", "spring"};
                static const char *const kExNeedles[] = {"recover", "reset", "threshold", "lowerbound", "upperbound", "maxscale"};
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, attrTid, kFiNeedles, 5, kExNeedles, 6,
                                                 outOffsets->attrFireIntervalOffsets, &outOffsets->attrFireIntervalCount);
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, attrTid, kScNeedles, 5, kExNeedles, 6,
                                                 outOffsets->attrScatterOffsets, &outOffsets->attrScatterCount);
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, attrTid, kRcNeedles, 4, kExNeedles, 6,
                                                 outOffsets->attrRecoilOffsets, &outOffsets->attrRecoilCount);
                if (!outOffsets->attrFireIntervalScaleOffset && outOffsets->attrFireIntervalCount > 0) {
                    outOffsets->attrFireIntervalScaleOffset = outOffsets->attrFireIntervalOffsets[0];
                }
                if (!outOffsets->attrFireIntervalScaleTwoOffset && outOffsets->attrFireIntervalCount > 1) {
                    outOffsets->attrFireIntervalScaleTwoOffset = outOffsets->attrFireIntervalOffsets[1];
                }
                if (!outOffsets->attrScatterRateOffset && outOffsets->attrScatterCount > 0) {
                    outOffsets->attrScatterRateOffset = outOffsets->attrScatterOffsets[0];
                }

                FFResolveODCGFields(&ctx, &mr, attrTid, outOffsets, logger);
            }

            uint32_t camCtrlBaseTid = FFFindTypeDef(&ctx, "COW.GamePlay", "CameraControllerBase");
            uint32_t springTid = FFFindTypeDef(&ctx, "COW.GamePlay", "NNBIBGIFEJP");
            uint32_t shakeTid = FFFindTypeDef(&ctx, "COW.GamePlay", "OJONAJONOAI");
            if (camCtrlBaseTid != UINT32_MAX) {
                uint32_t fSp = (springTid != UINT32_MAX) ? FFFindFieldOffsetByType(&ctx, camCtrlBaseTid, springTid, 0x10, 0x120, 0) : UINT32_MAX;
                if (fSp != UINT32_MAX) outOffsets->camBaseSpringRecoilOffset = fSp;
                uint32_t fSh = (shakeTid != UINT32_MAX) ? FFFindFieldOffsetByType(&ctx, camCtrlBaseTid, shakeTid, 0x10, 0x120, 0) : UINT32_MAX;
                if (fSh != UINT32_MAX) outOffsets->camBaseShakeCtrlOffset = fSh;
            }

            uint32_t assistTid = FFFindTypeDef(&ctx, "COW.GamePlay", "OJEPLDGCFEF");
            uint32_t oohTid = FFFindTypeDef(&ctx, "COW.GamePlay", "OOHBDOBKPCP");
            if (assistTid != UINT32_MAX && oohTid != UINT32_MAX) {
                uint32_t fHeur = FFFindFieldOffsetByType(&ctx, assistTid, oohTid, 0x10, 0x40, 1);
                if (fHeur == UINT32_MAX) fHeur = FFFindFieldOffsetByType(&ctx, assistTid, oohTid, 0x10, 0x40, 0);
                if (fHeur != UINT32_MAX) outOffsets->aimAssistHeuristicOffset = fHeur;
            }
            uint32_t fdajTid = FFFindTypeDef(&ctx, "COW.GamePlay", "FDAJGPHKDCE");
            if (oohTid != UINT32_MAX && fdajTid != UINT32_MAX) {
                uint32_t fEnt = FFFindFieldOffsetByType(&ctx, oohTid, fdajTid, 0x10, 0x40, 0);
                if (fEnt != UINT32_MAX) outOffsets->heuristicTargetEntityOffset = fEnt;
            }

            uint32_t weaponTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "LLKBKJNHFAO");
            uint32_t gunFeelTid = FFFindTypeDefAnyNS(&ctx, "COW", "", "WeaponGunFeelProfileData");
            uint32_t hfcaTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "HFCAFDGAPDF");
            uint32_t mmekTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "MMEKAHLMNPB");
            uint32_t wpnStateTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "BOCJHNFAEKF");
            uint32_t bmpiTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "BMPIOKOEOKK");
            uint32_t apjfTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "APJFAEELCKH");
            uint32_t jkcdTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "JKCDOBEMEAN");
            uint32_t cbepTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "CBEPKAHGBFJ");
            uint32_t cadeTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "CADEFBGCPFE");
            uint32_t jnhTid  = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "JNHPMNJDKEN");
            if (weaponTid != UINT32_MAX) outOffsets->resolvedWeaponTid = weaponTid;
            if (gunFeelTid != UINT32_MAX) outOffsets->resolvedGunFeelTid = gunFeelTid;

            static const char *const kWpnFiNeedles[] = {"fireinterval", "firerate", "shootinterval", "shootspeed"};
            static const char *const kWpnScNeedles[] = {"scatter", "spread", "accuracy", "bloom"};
            static const char *const kWpnRcNeedles[] = {"recoil", "kick", "cam"};
            static const char *const kWpnExNeedles[] = {"recover", "reset", "threshold", "cool", "time", "duration"};

            if (weaponTid != UINT32_MAX) {
                if (gunFeelTid != UINT32_MAX) {
                    uint32_t fGf = FFFindFieldOffsetByType(&ctx, weaponTid, gunFeelTid, 0x100, 0x800, 0);
                    if (fGf != UINT32_MAX) outOffsets->weaponGunFeelOffset = fGf;
                }
                if (hfcaTid != UINT32_MAX) {
                    uint32_t fMk = FFFindFieldOffsetByType(&ctx, weaponTid, hfcaTid, 0x40, 0x200, 0);
                    if (fMk != UINT32_MAX) outOffsets->weaponMmekOffset = fMk;
                } else if (mmekTid != UINT32_MAX) {
                    uint32_t fMk = FFFindFieldOffsetByType(&ctx, weaponTid, mmekTid, 0x40, 0x200, 0);
                    if (fMk != UINT32_MAX) outOffsets->weaponMmekOffset = fMk;
                }
                if (wpnStateTid != UINT32_MAX) {
                    uint32_t fSt = FFFindFieldOffsetByType(&ctx, weaponTid, wpnStateTid, 0x40, 0x200, 0);
                    if (fSt != UINT32_MAX) outOffsets->weaponStateObjOffset = fSt;
                    uint64_t kpcFn = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "KPCGMPFFLAE", 0);
                    if (kpcFn) {
                        uint32_t kpcInsns[96] = {0};
                        if (FFProcMemReadRetry(kpcFn, kpcInsns, sizeof(kpcInsns))) {
                            for (int k = 12; k < 95; ++k) {
                                // After `ldr x0, [x19, #stateOff]`, `ldrb w10, [x0, #boolOff]`
                                if ((kpcInsns[k] & 0xffc00000U) == 0xf9400000U &&
                                    ((kpcInsns[k] >> 5) & 0x1fU) == 19 &&
                                    ((kpcInsns[k] >> 10) & 0xfffU) * 8U == outOffsets->weaponStateObjOffset) {
                                    for (int j = k + 1; j < 96 && j <= k + 10; ++j) {
                                        if ((kpcInsns[j] & 0xffc00000U) == 0x39400000U &&
                                            ((kpcInsns[j] >> 5) & 0x1fU) == (kpcInsns[k] & 0x1fU)) {
                                            uint32_t bOff = (kpcInsns[j] >> 10) & 0xfffU;
                                            if (bOff >= 0x10 && bOff < 0x80) {
                                                outOffsets->weaponStateIsFiringOffset = bOff;
                                                break;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // TssSdtFloat fields on LLKBKJNHFAO: BCOBEBDNODK (0x330) & PBJLBAFKIND (0x4c8)
                uint32_t fTssFi = FFFindFieldOffsetInType(&ctx, weaponTid, "BCOBEBDNODK", NULL);
                if (fTssFi != UINT32_MAX && fTssFi >= 0x100 && fTssFi < 0x800) {
                    outOffsets->weaponTssFireIntervalOffset = fTssFi;
                    resolvedTssFire = YES;
                }
                uint32_t fTssSc = FFFindFieldOffsetInType(&ctx, weaponTid, "PBJLBAFKIND", NULL);
                if (fTssSc != UINT32_MAX && fTssSc >= 0x100 && fTssSc < 0x800) {
                    outOffsets->weaponTssScatterOffset = fTssSc;
                    resolvedTssScatter = YES;
                }
                if (!resolvedTssFire || !resolvedTssScatter) {
                    uint32_t wu[24] = {0};
                    if (FFReadTypeDef(&ctx, weaponTid, wu)) {
                        uint32_t wfStart = wu[8], wfCnt = wu[17] & 0xffffU;
                        uint64_t wfoArr = 0;
                        if (wfStart != 0xffffffffU && wfCnt > 0 &&
                            FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)weaponTid * 8ULL, &wfoArr) && wfoArr) {
                            for (uint32_t wk = 0; wk < wfCnt; ++wk) {
                                uint32_t wf[3] = {0};
                                if (!FFReadFieldDef(&ctx, wfStart + wk, wf)) break;
                                uint32_t foff = 0;
                                if (!FFProcReadU32Retry(wfoArr + (uint64_t)wk * 4ULL, &foff)) continue;
                                uint32_t wtt = 0, wSubTid = UINT32_MAX;
                                if (!FFReadIl2CppTypeInfo(&ctx, wf[1], &wtt, &wSubTid) || wtt != 17 || wSubTid == UINT32_MAX) continue;
                                uint32_t su[24] = {0};
                                if (!FFReadTypeDef(&ctx, wSubTid, su)) continue;
                                char sname[64] = {0};
                                const char *sn = FFMetaCStr(&ctx, su[0], sname, sizeof(sname));
                                if (strncmp(sn, "TssSdt", 6) != 0) continue;
                                if (!resolvedTssFire && foff >= 0x280 && foff <= 0x420) {
                                    outOffsets->weaponTssFireIntervalOffset = foff;
                                    resolvedTssFire = YES;
                                } else if (!resolvedTssScatter && foff >= 0x420 && foff <= 0x600) {
                                    outOffsets->weaponTssScatterOffset = foff;
                                    resolvedTssScatter = YES;
                                }
                            }
                        }
                    }
                }

                // SubStat (CADEFBGCPFE @ 0x848) across BMPIOKOEOKK / APJFAEELCKH / JKCDOBEMEAN / CBEPKAHGBFJ
                const uint32_t subOwners[4] = {bmpiTid, apjfTid, jkcdTid, cbepTid};
                if (cadeTid != UINT32_MAX) {
                    for (int oi = 0; oi < 4; ++oi) {
                        if (subOwners[oi] == UINT32_MAX) continue;
                        uint32_t fSub = FFFindFieldOffsetByType(&ctx, subOwners[oi], cadeTid, 0x400, 0x1000, 0);
                        if (fSub != UINT32_MAX) {
                            outOffsets->weaponSubStatOffset = fSub;
                            resolvedSubStat = YES;
                            break;
                        }
                    }
                }
                if (!resolvedSubStat) {
                    for (int oi = 0; oi < 4; ++oi) {
                        if (subOwners[oi] == UINT32_MAX) continue;
                        uint32_t fSub = FFFindFieldOffsetInType(&ctx, subOwners[oi], "HLNFKKHFNOK", NULL);
                        if (fSub != UINT32_MAX && fSub >= 0x400 && fSub < 0x1000) {
                            outOffsets->weaponSubStatOffset = fSub;
                            resolvedSubStat = YES;
                            break;
                        }
                    }
                }

                // BMPIOKOEOKK aiming hitInfo (0x878 NFBCILJMOGB) & useLastAim flag (0x880 APBAFOILCHB)
                if (bmpiTid != UINT32_MAX) {
                    uint32_t fHit = FFFindFieldOffsetInType(&ctx, bmpiTid, "NFBCILJMOGB", NULL);
                    if (fHit == UINT32_MAX && jnhTid != UINT32_MAX) {
                        fHit = FFFindFieldOffsetByType(&ctx, bmpiTid, jnhTid, 0x700, 0xc00, 0);
                    }
                    if (fHit != UINT32_MAX && fHit >= 0x700 && fHit < 0xc00) {
                        outOffsets->weaponHitInfoOffset = fHit;
                        resolvedWpnHitInfo = YES;
                    }
                    uint32_t fUseLast = FFFindFieldOffsetInType(&ctx, bmpiTid, "APBAFOILCHB", NULL);
                    if (fUseLast != UINT32_MAX && fUseLast >= 0x700 && fUseLast < 0xc00) {
                        outOffsets->bmpiUseLastAimOffset = fUseLast;
                        resolvedBmpiUseLastAim = YES;
                    } else if (resolvedWpnHitInfo) {
                        uint32_t bu[24] = {0};
                        if (FFReadTypeDef(&ctx, bmpiTid, bu)) {
                            uint32_t bfStart = bu[8], bfCnt = bu[17] & 0xffffU;
                            uint64_t bfoArr = 0;
                            if (bfStart != 0xffffffffU && bfCnt > 0 &&
                                FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)bmpiTid * 8ULL, &bfoArr) && bfoArr) {
                                for (uint32_t bk = 0; bk < bfCnt; ++bk) {
                                    uint32_t bf[3] = {0};
                                    if (!FFReadFieldDef(&ctx, bfStart + bk, bf)) break;
                                    uint32_t bfo = 0;
                                    if (!FFProcReadU32Retry(bfoArr + (uint64_t)bk * 4ULL, &bfo)) continue;
                                    if (bfo >= outOffsets->weaponHitInfoOffset + 4U && bfo <= outOffsets->weaponHitInfoOffset + 0x10U) {
                                        uint32_t btt = 0;
                                        if (FFReadIl2CppTypeInfo(&ctx, bf[1], &btt, NULL) && btt == 2) {
                                            outOffsets->bmpiUseLastAimOffset = bfo;
                                            resolvedBmpiUseLastAim = YES;
                                            break;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, weaponTid, kWpnFiNeedles, 4, kWpnExNeedles, 6,
                                                 outOffsets->weaponFireIntervalOffsets, &outOffsets->weaponFireIntervalCount);
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, weaponTid, kWpnScNeedles, 4, kWpnExNeedles, 6,
                                                 outOffsets->weaponScatterOffsets, &outOffsets->weaponScatterCount);
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, weaponTid, kWpnRcNeedles, 3, kWpnExNeedles, 6,
                                                 outOffsets->weaponRecoilOffsets, &outOffsets->weaponRecoilCount);

                // Obfuscated LLKBKJNHFAO & subclass float getters: LFPFBFJBDIP, GMPHCAKHNFK, KGLCPMPEILO, LCIEDDAOEIC
                outOffsets->fnWpnFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "LFPFBFJBDIP", 0);
                outOffsets->fnWpnFireInterval2 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "GMPHCAKHNFK", 0);
                outOffsets->fnWpnScatter = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "KGLCPMPEILO", 0);
                outOffsets->fnWpnScatter2 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "IKMJNIOMNGF", 2);
                outOffsets->fnWpnScatter3 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "IAAJBIOHJBG", 1);
                outOffsets->fnWpnScatter4 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "LOEJLCIIFJO", 0);
                outOffsets->fnWpnGunFeelGetter = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "LCIEDDAOEIC", 0);
                if (bmpiTid != UINT32_MAX) {
                    outOffsets->fnBmpiFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, bmpiTid, "LFPFBFJBDIP", 0);
                    outOffsets->fnBmpiFireInterval2 = FFFindACMethodAddr(&ctx, mr.ufBase, bmpiTid, "GMPHCAKHNFK", 0);
                    outOffsets->fnBmpiScatter       = FFFindACMethodAddr(&ctx, mr.ufBase, bmpiTid, "KGLCPMPEILO", 0);
                }
                if (jkcdTid != UINT32_MAX) {
                    outOffsets->fnJkcdFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, jkcdTid, "LFPFBFJBDIP", 0);
                    outOffsets->fnJkcdFireInterval2 = FFFindACMethodAddr(&ctx, mr.ufBase, jkcdTid, "GMPHCAKHNFK", 0);
                    outOffsets->fnJkcdScatter       = FFFindACMethodAddr(&ctx, mr.ufBase, jkcdTid, "KGLCPMPEILO", 0);
                }
                if (cbepTid != UINT32_MAX) {
                    outOffsets->fnCbepFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, cbepTid, "LFPFBFJBDIP", 0);
                }

                if (outOffsets->fnWpnGunFeelGetter) {
                    uint32_t gfOff = FFExtractGetterFieldOffset(outOffsets->fnWpnGunFeelGetter, NO, YES);
                    if (gfOff >= 0x100 && gfOff < 0x1000) outOffsets->weaponGunFeelOffset = gfOff;
                }
                const uint32_t wpnCheckTids[7] = {
                    weaponTid, bmpiTid, jkcdTid, cbepTid,
                    FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "AIAMHLHALBL"),
                    FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "FKHKILGCKEJ"),
                    FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "KAOLADGABLG")
                };
                const uint32_t subCheckTids[3] = {
                    cadeTid, apjfTid, FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "NLHFMKODIGB")
                };
                const uint64_t wpnFiFns[7] = {
                    outOffsets->fnWpnFireInterval1, outOffsets->fnWpnFireInterval2,
                    outOffsets->fnBmpiFireInterval1, outOffsets->fnBmpiFireInterval2,
                    outOffsets->fnJkcdFireInterval1, outOffsets->fnJkcdFireInterval2,
                    outOffsets->fnCbepFireInterval1
                };
                uint32_t subDyn[FF_MAX_TUNING_OFFSETS] = {0};
                uint32_t subDynCnt = 0;
                for (int m = 0; m < 7; ++m) {
                    uint64_t fn = wpnFiFns[m];
                    if (!fn) continue;
                    BOOL seenPrev = NO;
                    for (int p = 0; p < m; ++p) if (wpnFiFns[p] == fn) { seenPrev = YES; break; }
                    if (seenPrev) continue;
                    FFFloatHit hits[24];
                    int nh = FFExtractMethodFloatHitsFollowTail(fn, hits, 24, NO);
                    for (int i = 0; i < nh; ++i) {
                        if (hits[i].parentOff == 0) {
                            for (int ti = 0; ti < 7; ++ti) {
                                if (wpnCheckTids[ti] != UINT32_MAX &&
                                    FFIsTypeFieldWithTType(&ctx, wpnCheckTids[ti], hits[i].fieldOff, 0x0cU)) {
                                    FFAddUniqueTuningOff(outOffsets->weaponFireIntervalOffsets, &outOffsets->weaponFireIntervalCount, hits[i].fieldOff);
                                    break;
                                }
                            }
                        } else if (hits[i].parentOff == outOffsets->weaponSubStatOffset) {
                            for (int si = 0; si < 3; ++si) {
                                if (subCheckTids[si] != UINT32_MAX &&
                                    FFIsTypeFieldWithTType(&ctx, subCheckTids[si], hits[i].fieldOff, 0x0cU)) {
                                    FFAddUniqueTuningOff(subDyn, &subDynCnt, hits[i].fieldOff);
                                    break;
                                }
                            }
                        }
                    }
                }
                const uint64_t wpnScFns[3] = {
                    outOffsets->fnWpnScatter, outOffsets->fnBmpiScatter, outOffsets->fnJkcdScatter
                };
                for (int m = 0; m < 3; ++m) {
                    uint64_t fn = wpnScFns[m];
                    if (!fn) continue;
                    BOOL seenPrev = NO;
                    for (int p = 0; p < m; ++p) if (wpnScFns[p] == fn) { seenPrev = YES; break; }
                    if (seenPrev) continue;
                    FFFloatHit hits[24];
                    int nh = FFExtractMethodFloatHitsFollowTail(fn, hits, 24, NO);
                    for (int i = 0; i < nh; ++i) {
                        if (hits[i].parentOff == 0) {
                            for (int ti = 0; ti < 7; ++ti) {
                                if (wpnCheckTids[ti] != UINT32_MAX &&
                                    FFIsTypeFieldWithTType(&ctx, wpnCheckTids[ti], hits[i].fieldOff, 0x0cU)) {
                                    FFAddUniqueTuningOff(outOffsets->weaponScatterOffsets, &outOffsets->weaponScatterCount, hits[i].fieldOff);
                                    break;
                                }
                            }
                        } else if (hits[i].parentOff == outOffsets->weaponGunFeelOffset && gunFeelTid != UINT32_MAX) {
                            if (FFIsTypeFieldWithTType(&ctx, gunFeelTid, hits[i].fieldOff, 0x0cU)) {
                                FFAddUniqueTuningOff(outOffsets->gunFeelScatterOffsets, &outOffsets->gunFeelScatterCount, hits[i].fieldOff);
                            }
                        } else if (hits[i].parentOff == outOffsets->weaponSubStatOffset) {
                            for (int si = 0; si < 3; ++si) {
                                if (subCheckTids[si] != UINT32_MAX &&
                                    FFIsTypeFieldWithTType(&ctx, subCheckTids[si], hits[i].fieldOff, 0x0cU)) {
                                    FFAddUniqueTuningOff(outOffsets->weaponSubStatScatterOffsets, &outOffsets->weaponSubStatScatterCount, hits[i].fieldOff);
                                    break;
                                }
                            }
                        }
                    }
                }
                if (subDynCnt == 0 && cadeTid != UINT32_MAX) {
                    FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, cadeTid, kWpnFiNeedles, 4, kWpnExNeedles, 6,
                                                     subDyn, &subDynCnt);
                }
                for (uint32_t i = 0; i < subDynCnt; ++i) {
                    FFAddUniqueTuningOff(outOffsets->weaponSubStatFloatOffsets, &outOffsets->weaponSubStatFloatCount, subDyn[i]);
                }
            }
            if (gunFeelTid != UINT32_MAX) {
                static const char *const kGfRcNeedles[] = {"recoil", "kick", "shake", "climb", "pitch", "yaw", "spring", "punch", "cam"};
                static const char *const kGfScNeedles[] = {"scatter", "spread", "accuracy", "bloom", "deviation"};
                static const char *const kGfExNeedles[] = {"recover", "reset", "speed", "time", "duration", "damp", "cool", "limit", "threshold"};
                FFScanMatchingTuningFieldsAndMethods(&ctx, mr.ufBase, gunFeelTid, kGfRcNeedles, 9, kGfExNeedles, 9, YES,
                                                     outOffsets->gunFeelRecoilOffsets, &outOffsets->gunFeelRecoilCount);
                FFScanMatchingTuningFieldsAndMethods(&ctx, mr.ufBase, gunFeelTid, kGfScNeedles, 5, kGfExNeedles, 9, NO,
                                                     outOffsets->gunFeelScatterOffsets, &outOffsets->gunFeelScatterCount);
            }
            if (mmekTid != UINT32_MAX) {
                uint32_t jnhTid = FFFindTypeDef(&ctx, "COW.GamePlay", "JNHPMNJDKEN");
                uint32_t vecTid = FFFindTypeDef(&ctx, "UnityEngine", "Vector3");
                if (jnhTid != UINT32_MAX) {
                    uint32_t fJnh = FFFindFieldOffsetByType(&ctx, mmekTid, jnhTid, 0x10, 0x60, 0);
                    if (fJnh != UINT32_MAX) outOffsets->mmekAimInfoOffset = fJnh;
                }
                if (vecTid != UINT32_MAX) {
                    uint32_t fOrg = FFFindFieldOffsetByType(&ctx, mmekTid, vecTid, 0x20, 0x80, 0);
                    if (fOrg != UINT32_MAX) outOffsets->mmekOriginOffset = fOrg;
                }
            }
            uint32_t nlhfTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "NLHFMKODIGB");
            FFResolveExtraScatterOffsets(&ctx, &mr, attrTid, weaponTid, bmpiTid, jkcdTid, cbepTid, cadeTid, apjfTid, nlhfTid, gunFeelTid, outOffsets);
            FFResolveReloadAndGameVar(&ctx, &mr, playerTid, weaponTid, bmpiTid, attrTid, outOffsets, logger);
            FFResolveSilentAimAndAmmoOffsets(&ctx, &mr, attrTid, weaponTid, bmpiTid, jkcdTid, cbepTid, outOffsets, logger);
            FFLog(logger, @"Dynamic Tunings: fi1=%#x fi2=%#x sc=%#x attr(%u/%u/%u)[%#x,%#x] wpn(%u/%u/%u) gf(%u/%u)[%#x] rT=%#x/%#x st=%#x+%#x fcam=%#x eAim=%#x ammo=%#x/%#x voff=%#x gdt=%u:%#x",
                  outOffsets->attrFireIntervalScaleOffset,
                  outOffsets->attrFireIntervalScaleTwoOffset,
                  outOffsets->attrScatterRateOffset,
                  outOffsets->attrFireIntervalCount, outOffsets->attrScatterCount, outOffsets->attrRecoilCount,
                  outOffsets->attrScatterCount > 0 ? outOffsets->attrScatterOffsets[0] : 0,
                  outOffsets->attrRecoilCount > 0 ? outOffsets->attrRecoilOffsets[0] : 0,
                  outOffsets->weaponFireIntervalCount, outOffsets->weaponScatterCount, outOffsets->weaponRecoilCount,
                  outOffsets->gunFeelRecoilCount, outOffsets->gunFeelScatterCount,
                  outOffsets->gunFeelRecoilCount > 0 ? outOffsets->gunFeelRecoilOffsets[0] : 0,
                  outOffsets->playerRecoilTimer1Offset, outOffsets->playerRecoilTimer2Offset,
                  outOffsets->weaponStateObjOffset, outOffsets->weaponStateIsFiringOffset,
                  outOffsets->playerFollowCamOffset,
                  outOffsets->playerEAimAssistOffset,
                  outOffsets->attrIsAmmoFreeOffset, outOffsets->weaponCurAmmoOffset,
                  outOffsets->weaponAimVtableOffset,
                  (unsigned)outOffsets->silentGadgetMode, outOffsets->silentGadgetVecOff);
            if (outOffsets->attrFireIntervalCount == 0 && outOffsets->attrScatterCount == 0) {
                FFLog(logger, @"AttrProbe: fi1Fn=%#llx(r=%d,0=%#x) fi2Fn=%#llx scFn=%#llx(r=%d,0=%#x)",
                      dbgFi1Fn, dbgFi1Read ? 1 : 0, dbgFi1Ins0,
                      dbgFi2Fn,
                      dbgScFn, dbgScRead ? 1 : 0, dbgScIns0);
            }

            struct { FFBoneSlot slot; const char *getter; } boneMap[] = {
                {FFBoneHead, "get_HeadBoneTransform"},
                {FFBoneNeck, "get_NeckBone"},
                {FFBoneSpine, "get_SpineBoneTransform"},
                {FFBoneHips, "get_HipsBoneTransform"},
                {FFBoneLeftUpperArm, "get_ArmBoneLeft"},
                {FFBoneRightUpperArm, "get_ArmBoneRight"},
                {FFBoneLeftForeArm, "get_LeftForeArmTF"},
                {FFBoneRightForeArm, "get_RightForeArmTF"},
                {FFBoneLeftHand, "get_HandBoneLeft"},
                {FFBoneRightHand, "get_HandBoneRight"},
                {FFBoneLeftThigh, "get_LegBoneLeft"},
                {FFBoneRightThigh, "get_LegBoneRight"},
                {FFBoneLeftFoot, "get_FootBoneLeft"},
                {FFBoneRightFoot, "get_FootBoneRight"},
                {FFBoneRoot, "get_RootTransform"},
            };
            for (size_t b = 0; b < sizeof(boneMap)/sizeof(boneMap[0]); ++b) {
                uint64_t fn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, boneMap[b].getter, 0);
                uint32_t boff = FFExtractGetterFieldOffset(fn, NO, YES);
                if (boff >= 0x100 && boff < 0x3800) {
                    outOffsets->boneOffsets[boneMap[b].slot] = boff;
                }
            }
            {
                uint64_t shFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_ShoulderBoneTransform", 0);
                uint32_t shOff = FFExtractGetterFieldOffset(shFn, NO, YES);
                if (shOff >= 0x100 && shOff < 0x3800) {
                    outOffsets->spineChestOffset = shOff;
                }
            }

            // Live PhysX crosshair raycast fields (LastAimingInfoFromWeapon & LastAimingTargetFromWeapon)
            {
                uint64_t aimInfoFn = FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "get_LastAimingInfoFromWeapon", 0);
                uint32_t aimInfoOff = FFExtractGetterFieldOffset(aimInfoFn, NO, YES);
                if (aimInfoOff >= 0x400 && aimInfoOff < 0x3800) {
                    outOffsets->playerLastAimInfoOffset = aimInfoOff;
                }
                uint32_t fAdj = FFFindFieldOffsetInType(&ctx, playerTid, "LastAimingInfoFromWeaponAdjusted", NULL);
                if (fAdj != UINT32_MAX && fAdj >= 0x400 && fAdj < 0x3800) {
                    outOffsets->playerLastAimAdjustedOffset = fAdj;
                }
                uint32_t fAimT = FFFindFieldOffsetInType(&ctx, playerTid, "DIAAHLHEFCM", NULL);
                if (fAimT != UINT32_MAX && fAimT >= 0x400 && fAimT < 0x3800) {
                    outOffsets->playerLastUpdateAimingTimeOffset = fAimT;
                    resolvedAimTime = YES;
                }
                uint32_t fWait = FFFindFieldOffsetInType(&ctx, playerTid, "GJBBOBBABLN", NULL);
                if (fWait != UINT32_MAX && fWait >= 0x400 && fWait < 0x3800) {
                    outOffsets->playerAimAdjustWaitFlagOffset = fWait;
                    resolvedAimWaitFlag = YES;
                }
                uint32_t fForce = FFFindFieldOffsetInType(&ctx, playerTid, "OMCJJKEFDPC", NULL);
                if (fForce != UINT32_MAX && fForce >= 0x400 && fForce < 0x3800) {
                    outOffsets->playerForceUpdateAimingFlagOffset = fForce;
                    resolvedForceAimFlag = YES;
                }
                uint32_t aimInfoTypeIdx = UINT32_MAX;
                uint32_t pu[24] = {0};
                if (FFReadTypeDef(&ctx, playerTid, pu)) {
                    uint32_t pfStart = pu[8];
                    uint32_t pfCnt = pu[17] & 0xffffU;
                    uint64_t pfoArr = 0;
                    if (pfStart != 0xffffffffU && pfCnt > 0 &&
                        FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)playerTid * 8ULL, &pfoArr) && pfoArr) {
                        uint32_t bestTargetOff = UINT32_MAX;
                        uint32_t bestTimeOff = 0;
                        uint32_t flag1Off = UINT32_MAX, flag2Off = UINT32_MAX;
                        for (uint32_t k = 0; k < pfCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFReadFieldDef(&ctx, pfStart + k, f)) break;
                            uint32_t foff = 0;
                            if (!FFProcReadU32Retry(pfoArr + (uint64_t)k * 4ULL, &foff)) continue;
                            if (foff == outOffsets->playerLastAimInfoOffset) {
                                aimInfoTypeIdx = f[1];
                            } else if (outOffsets->playerLastAimInfoOffset &&
                                       foff < outOffsets->playerLastAimInfoOffset &&
                                       foff + 0x10U >= outOffsets->playerLastAimInfoOffset) {
                                uint32_t tt = 0;
                                if (FFReadIl2CppTypeInfo(&ctx, f[1], &tt, NULL) && tt == 0x0cU && foff > bestTimeOff) {
                                    bestTimeOff = foff;
                                }
                            } else if (outOffsets->playerLastAimInfoOffset &&
                                       foff > outOffsets->playerLastAimInfoOffset &&
                                       foff <= outOffsets->playerLastAimInfoOffset + 0x10U) {
                                uint32_t tt = 0, subTid = UINT32_MAX;
                                if (FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid) && tt == 18 && subTid != UINT32_MAX) {
                                    outOffsets->playerAuxAimInfoOffset = foff;
                                }
                            }
                            if (fAdj != UINT32_MAX && foff > fAdj && foff <= fAdj + 0x18U) {
                                uint32_t tt = 0, subTid = UINT32_MAX;
                                if (FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid)) {
                                    if (tt == 2 && foff <= fAdj + 4U) {
                                        if (foff < flag1Off) { flag2Off = flag1Off; flag1Off = foff; }
                                        else if (foff > flag1Off && foff < flag2Off) { flag2Off = foff; }
                                    } else if (tt == 18 && foff < bestTargetOff) {
                                        bestTargetOff = foff;
                                    }
                                }
                            }
                        }
                        if (!resolvedAimTime && bestTimeOff != 0) {
                            outOffsets->playerLastUpdateAimingTimeOffset = bestTimeOff;
                            resolvedAimTime = YES;
                        }
                        if (!resolvedAimWaitFlag && flag1Off != UINT32_MAX) {
                            outOffsets->playerAimAdjustWaitFlagOffset = flag1Off;
                            resolvedAimWaitFlag = YES;
                        }
                        if (!resolvedForceAimFlag && flag2Off != UINT32_MAX) {
                            outOffsets->playerForceUpdateAimingFlagOffset = flag2Off;
                            resolvedForceAimFlag = YES;
                        }
                        if (bestTargetOff != UINT32_MAX) {
                            outOffsets->playerLastAimTargetOffset = bestTargetOff;
                        }
                    }
                }
                if (aimInfoTypeIdx != UINT32_MAX) {
                    uint32_t hitInfoTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, aimInfoTypeIdx);
                    if (hitInfoTid != UINT32_MAX) {
                        uint32_t hu[24] = {0};
                        if (FFReadTypeDef(&ctx, hitInfoTid, hu)) {
                            uint32_t hfStart = hu[8], hfCnt = hu[17] & 0xffffU;
                            uint64_t hfoArr = 0;
                            uint32_t vecCount = 0;
                            BOOL gotHitPart = NO, gotDist = NO;
                            if (hfStart != 0xffffffffU && hfCnt > 0 &&
                                FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)hitInfoTid * 8ULL, &hfoArr) && hfoArr) {
                                for (uint32_t k = 0; k < hfCnt; ++k) {
                                    uint32_t f[3] = {0};
                                    if (!FFReadFieldDef(&ctx, hfStart + k, f)) break;
                                    uint32_t foff = 0;
                                    if (!FFProcReadU32Retry(hfoArr + (uint64_t)k * 4ULL, &foff)) continue;
                                    uint32_t tt = 0, subTid = UINT32_MAX;
                                    if (!FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid)) continue;
                                    if (tt == 0x08U && !gotHitPart && foff >= 0x40 && foff <= 0x80) {
                                        outOffsets->aimInfoHitPartOffset = foff;
                                        gotHitPart = YES;
                                        continue;
                                    }
                                    if (tt == 0x0cU && !gotDist && foff >= 0x40 && foff <= 0x80) {
                                        outOffsets->aimInfoDistanceOffset = foff;
                                        gotDist = YES;
                                        continue;
                                    }
                                    if (subTid == UINT32_MAX) continue;
                                    uint32_t su[24] = {0};
                                    if (!FFReadTypeDef(&ctx, subTid, su)) continue;
                                    NSString *sname = FFMetaStr(&ctx, su[0]);
                                    if (tt == 18 && [sname isEqualToString:@"GameObject"] && foff >= 0x10 && foff <= 0x40) {
                                        outOffsets->aimInfoGameObjOffset = foff;
                                    } else if (tt == 18 && [sname isEqualToString:@"Collider"] && foff >= 0x10 && foff <= 0x40) {
                                        outOffsets->aimInfoColliderOffset = foff;
                                    } else if (tt == 17 && [sname isEqualToString:@"Vector3"] && foff >= 0x20 && foff <= 0x60) {
                                        if (vecCount == 0) outOffsets->aimInfoPointOffset = foff;
                                        else if (vecCount == 1) outOffsets->aimInfoNormalOffset = foff;
                                        else if (vecCount == 2) outOffsets->aimInfoTraceVecOffset = foff;
                                        else if (vecCount == 3) outOffsets->aimInfoStartPosOffset = foff;
                                        vecCount++;
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if (outOffsets->playerHeadTFOffset && outOffsets->playerHeadTFOffset != 0x720) {
                int32_t headDelta = (int32_t)outOffsets->playerHeadTFOffset - 0x720;
                if (headDelta >= -0x200 && headDelta <= 0x200) {
                    for (size_t b = 0; b < FFBoneCount; ++b) {
                        if (outOffsets->eagerBoneOffsets[b] >= 0x700 && outOffsets->eagerBoneOffsets[b] < 0x800) {
                            outOffsets->eagerBoneOffsets[b] = (uint32_t)((int32_t)outOffsets->eagerBoneOffsets[b] + headDelta);
                        }
                    }
                }
            }
            if (outOffsets->playerHeadTFOffset) {
                outOffsets->eagerBoneOffsets[FFBoneHead] = outOffsets->playerHeadTFOffset;
            }
            if (outOffsets->boneOffsets[FFBoneLeftForeArm]) {
                outOffsets->eagerBoneOffsets[FFBoneLeftForeArm] = outOffsets->boneOffsets[FFBoneLeftForeArm];
            }
            if (outOffsets->boneOffsets[FFBoneRightForeArm]) {
                outOffsets->eagerBoneOffsets[FFBoneRightForeArm] = outOffsets->boneOffsets[FFBoneRightForeArm];
            }
            if (outOffsets->boneOffsets[FFBoneRoot]) {
                outOffsets->eagerBoneOffsets[FFBoneRoot] = outOffsets->boneOffsets[FFBoneRoot];
            }

            // Locate Player->JOACEPLLDFP (+0x16b8) and its Dictionary<string, ADMNGLOGIDL> (+0x10)
            uint32_t boneResTid = FFFindTypeDef(&ctx, "", "JOACEPLLDFP");
            if (boneResTid != UINT32_MAX) {
                uint32_t pu[24] = {0};
                if (FFReadTypeDef(&ctx, playerTid, pu)) {
                    uint32_t pfStart = pu[8];
                    uint32_t pfCnt = pu[17] & 0xffffU;
                    uint64_t pfoArr = 0;
                    if (pfStart != 0xffffffffU && pfCnt > 0 &&
                        FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)playerTid * 8ULL, &pfoArr) && pfoArr) {
                        for (uint32_t k = 0; k < pfCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFReadFieldDef(&ctx, pfStart + k, f)) break;
                            uint32_t foff = 0;
                            if (!FFProcReadU32Retry(pfoArr + (uint64_t)k * 4ULL, &foff)) continue;
                            if (foff < 0x100 || foff > 0x4000) continue;
                            uint32_t tt = 0, subTid = UINT32_MAX;
                            if (FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid) && tt == 18 && subTid == boneResTid) {
                                outOffsets->playerBoneResolverOffset = foff;
                                break;
                            }
                        }
                    }
                }
                uint32_t bu[24] = {0};
                if (FFReadTypeDef(&ctx, boneResTid, bu)) {
                    uint32_t bfStart = bu[8];
                    uint32_t bfCnt = bu[17] & 0xffffU;
                    uint64_t bfoArr = 0;
                    if (bfStart != 0xffffffffU && bfCnt > 0 &&
                        FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)boneResTid * 8ULL, &bfoArr) && bfoArr) {
                        for (uint32_t k = 0; k < bfCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFReadFieldDef(&ctx, bfStart + k, f)) break;
                            if (f[1] >= 500000U) continue;
                            uint32_t foff = 0;
                            if (!FFProcReadU32Retry(bfoArr + (uint64_t)k * 4ULL, &foff)) continue;
                            if (foff < 0x10 || foff > 0x60) continue;
                            uint64_t tp = 0;
                            if (!ctx.typesTable || !FFProcReadU64Retry(ctx.typesTable + (uint64_t)f[1] * 8ULL, &tp) ||
                                tp < 0x100000000ULL || tp >= 0x0000800000000000ULL) continue;
                            struct __attribute__((packed)) { uint64_t dv; uint32_t attrs; } tData = {0, 0};
                            if (!FFProcMemReadRetry(tp, &tData, sizeof(tData))) continue;
                            uint64_t dv = tData.dv;
                            uint32_t tt = (tData.attrs >> 16) & 0xffU;
                            if (tt == 21 && dv >= 0x100000000ULL && dv < 0x0000800000000000ULL) {
                                uint64_t baseTp = 0;
                                uint32_t baseTid = UINT32_MAX;
                                if (!FFProcReadU64Retry(dv, &baseTp) || !baseTp) continue;
                                if (!FFReadIl2CppTypePtrInfo(&ctx, baseTp, NULL, &baseTid)) continue;
                                uint32_t dtu[24] = {0};
                                if (baseTid < ctx.tdCount && FFReadTypeDef(&ctx, baseTid, dtu)) {
                                    NSString *dname = FFMetaStr(&ctx, dtu[0]);
                                    if ([dname hasPrefix:@"Dictionary`2"]) {
                                        outOffsets->boneResolverDictOffset = foff;
                                        break;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        if (iceWallTid != UINT32_MAX) {
            uint64_t fn = FFFindACMethodAddr(&ctx, mr.ufBase, iceWallTid, "get_LevelIceWall", 0);
            uint32_t off = FFExtractGetterFieldOffset(fn, NO, YES);
            if (off) outOffsets->iceWallLevelIceWallOffset = off;
        }
        if (lvlIceWallTid != UINT32_MAX) {
            uint32_t fBase = FFFindFieldOffsetInType(&ctx, lvlIceWallTid, "m_IceWallTrigger", NULL);
            if (fBase != UINT32_MAX) {
                FFLog(logger, @"LevelIceWall m_IceWallTrigger=%#x", fBase);
            }
            uint32_t iu[24] = {0};
            if (FFReadTypeDef(&ctx, lvlIceWallTid, iu)) {
                uint32_t ifStart = iu[8], ifCnt = iu[17] & 0xffffU;
                uint64_t ifoArr = 0;
                uint32_t vecTypeIdx = UINT32_MAX, quatTypeIdx = UINT32_MAX;
                if (ifStart != 0xffffffffU && ifCnt > 0 &&
                    FFProcReadU64Retry(ctx.fieldOffsetsTable + (uint64_t)lvlIceWallTid * 8ULL, &ifoArr) && ifoArr) {
                    for (uint32_t k = 0; k < ifCnt; ++k) {
                        uint32_t f[3] = {0};
                        if (!FFReadFieldDef(&ctx, ifStart + k, f)) break;
                        uint32_t foff = 0;
                        if (!FFProcReadU32Retry(ifoArr + (uint64_t)k * 4ULL, &foff)) continue;
                        uint32_t tt = 0, subTid = UINT32_MAX;
                        if (!FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid)) continue;
                        if (playerTid != UINT32_MAX && subTid == playerTid && foff >= 0x180 && foff <= 0x200) {
                            outOffsets->levelIceWallOwnerOffset = foff;
                        }
                        if (tt == 17 && subTid != UINT32_MAX && foff >= 0x1d0 && foff <= 0x220) {
                            uint32_t subFields = 0;
                            uint32_t su[24] = {0};
                            if (FFReadTypeDef(&ctx, subTid, su)) {
                                subFields = su[17] & 0xffffU;
                                // UnityEngine.Vector3 has >= 3 fields (x,y,z), Quaternion has 4 (x,y,z,w) -> match pos before rot (+12B apart)
                                if (k + 1 < ifCnt) {
                                    uint32_t nf[3] = {0};
                                    if (FFReadFieldDef(&ctx, ifStart + k + 1, nf)) {
                                        uint32_t nfo = 0;
                                        uint32_t ntt = 0, nSubTid = UINT32_MAX;
                                        if (FFProcReadU32Retry(ifoArr + (uint64_t)(k + 1) * 4ULL, &nfo) &&
                                            FFReadIl2CppTypeInfo(&ctx, nf[1], &ntt, &nSubTid) && ntt == 17 && nfo == foff + 12U) {
                                            vecTypeIdx = subTid;
                                            quatTypeIdx = nSubTid;
                                            outOffsets->levelIceWallPosOffset = foff;
                                            outOffsets->levelIceWallRotOffset = nfo;
                                            (void)vecTypeIdx; (void)quatTypeIdx; (void)subFields;
                                            break;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        BOOL verifiedFacadeTI = (resolvedFacadeRVA != 0) ||
            FFVerifyLiveTypeInfoExact(mr.ufBase, outOffsets->gameFacadeTypeInfoRVA,
                                      outOffsets->il2cppClassNameOffset, "COW", "GameFacade");
        BOOL verifiedMatchGameTI = (resolvedMatchGameRVA != 0) ||
            FFVerifyLiveTypeInfoExact(mr.ufBase, outOffsets->matchGameTypeInfoRVA,
                                      outOffsets->il2cppClassNameOffset, "COW", "MatchGame");
        BOOL verifiedBaseGameTI = (resolvedBaseGameRVA != 0) ||
            FFVerifyLiveTypeInfoExact(mr.ufBase, outOffsets->baseGameTypeInfoRVA,
                                      outOffsets->il2cppClassNameOffset, "GCommon", "BaseGame");
        BOOL verifiedPlayerTI = (resolvedPlayerRVA != 0) ||
            FFVerifyLiveTypeInfoExact(mr.ufBase, outOffsets->playerTypeInfoRVA,
                                      outOffsets->il2cppClassNameOffset, "COW.GamePlay", "Player");

        outOffsets->hasCoreTypeDefs = (facadeTid != UINT32_MAX &&
                                       matchGameTid != UINT32_MAX &&
                                       baseGameTid != UINT32_MAX &&
                                       playerTid != UINT32_MAX);
        outOffsets->hasMatchCollections = matchColsDiscovered;
        outOffsets->hasVerifiedTypeInfos = (verifiedFacadeTI &&
                                            verifiedMatchGameTI &&
                                            verifiedBaseGameTI &&
                                            verifiedPlayerTI);
        outOffsets->hasGunFeelTunings = (outOffsets->gunFeelRecoilCount > 0 || outOffsets->gunFeelScatterCount > 0);
        BOOL hasRequiredNewFields = (resolvedAimTime && resolvedAimWaitFlag && resolvedForceAimFlag &&
                                     resolvedSubStat && resolvedWpnHitInfo && resolvedBmpiUseLastAim &&
                                     resolvedTssFire && resolvedTssScatter &&
                                     outOffsets->weaponSubStatFloatCount > 0 &&
                                     outOffsets->weaponGunFeelOffset != 0);

        BOOL complete = (outOffsets->hasCoreTypeDefs &&
                         outOffsets->hasMatchCollections &&
                         outOffsets->hasVerifiedTypeInfos &&
                         outOffsets->hasGunFeelTunings &&
                         hasRequiredNewFields);
        BOOL hasAttrs = (outOffsets->attrFireIntervalCount > 0 &&
                         (outOffsets->attrScatterCount > 0 || outOffsets->attrScatterObjCount > 0));
        BOOL hasWpn = (outOffsets->weaponFireIntervalCount > 0 ||
                       outOffsets->weaponScatterCount > 0 ||
                       outOffsets->weaponSubStatScatterCount > 0);
        outOffsets->completeDynamic = complete;
        outOffsets->hasFullCombatTunings = (complete && hasAttrs && hasWpn && outOffsets->hasGunFeelTunings);
        outOffsets->resolvedSourceSummary = outOffsets->hasFullCombatTunings
            ? @"Động (Full)"
            : (complete ? @"Động" : @"Động (cơ bản)");

        FFLog(logger, @"Dynamic Aim/BMPI: aimT=%#x wait=%#x force=%#x hit=%#x lastAim=%#x sub=%#x(%u:%#x) tss=%#x/%#x flags(core=%d,cols=%d,ti=%d,gf=%d,new=%d)",
              outOffsets->playerLastUpdateAimingTimeOffset,
              outOffsets->playerAimAdjustWaitFlagOffset,
              outOffsets->playerForceUpdateAimingFlagOffset,
              outOffsets->weaponHitInfoOffset,
              outOffsets->bmpiUseLastAimOffset,
              outOffsets->weaponSubStatOffset,
              outOffsets->weaponSubStatFloatCount,
              outOffsets->weaponSubStatFloatCount > 0 ? outOffsets->weaponSubStatFloatOffsets[0] : 0,
              outOffsets->weaponTssFireIntervalOffset,
              outOffsets->weaponTssScatterOffset,
              outOffsets->hasCoreTypeDefs ? 1 : 0,
              outOffsets->hasMatchCollections ? 1 : 0,
              outOffsets->hasVerifiedTypeInfos ? 1 : 0,
              outOffsets->hasGunFeelTunings ? 1 : 0,
              hasRequiredNewFields ? 1 : 0);

        if (complete && procInfo->hasUUID) {
            FFSaveCachedOffsets(procInfo->unityFrameworkUUID, procInfo->unityFrameworkBase, outOffsets);
        } else if (!complete) {
            FFLog(logger, @"Partial metadata (gf=%u mg=%u bg=%u pl=%u cols=%d ti=%d/%d/%d/%d gfCnt=%u new=%d) -> giữ kết quả từng phần, chưa lưu cache",
                  facadeTid, matchGameTid, baseGameTid, playerTid,
                  outOffsets->hasMatchCollections ? 1 : 0,
                  verifiedFacadeTI ? 1 : 0, verifiedMatchGameTI ? 1 : 0,
                  verifiedBaseGameTI ? 1 : 0, verifiedPlayerTI ? 1 : 0,
                  outOffsets->gunFeelRecoilCount,
                  hasRequiredNewFields ? 1 : 0);
        }
        FFFreeIL2CPPContext(&ctx);
    } else {
        FFFreeIL2CPPContext(&ctx);
        outOffsets->fromDynamicResolver = NO;
        outOffsets->completeDynamic = NO;
        outOffsets->resolvedSourceSummary = @"Baseline";
        FFLog(logger, @"Metadata dynamic parse fallback -> dùng baseline v1.135.1");
        return YES;
    }
    return YES;
}

static void FFAppendUniqueFloatHits(FFFloatHit *dst, int *ioCnt, int maxCnt, const FFFloatHit *src, int srcCnt) {
    for (int i = 0; i < srcCnt; ++i) {
        FFAddUniqueFloatHit(dst, ioCnt, maxCnt, src[i].parentOff, src[i].fieldOff, src[i].fromFloatReg);
    }
}

BOOL FFProbeResidentCombatMethods(const FFTargetProcessInfo *procInfo,
                                  FFGameOffsets *ioOffsets,
                                  void (^logger)(NSString *line)) {
    if (!procInfo || !ioOffsets || !ioOffsets->valid) return NO;

    uint32_t prevAttrs = ioOffsets->attrFireIntervalCount + ioOffsets->attrScatterCount + ioOffsets->attrScatterObjCount;
    uint32_t prevWpn = ioOffsets->weaponFireIntervalCount + ioOffsets->weaponScatterCount + ioOffsets->weaponSubStatScatterCount;
    uint32_t prevGf = ioOffsets->gunFeelRecoilCount + ioOffsets->gunFeelScatterCount;
    uint32_t prevGfOff = ioOffsets->weaponGunFeelOffset;
    uint32_t prevSubCnt = ioOffsets->weaponSubStatFloatCount;
    uint32_t prevSub0 = prevSubCnt > 0 ? ioOffsets->weaponSubStatFloatOffsets[0] : 0;
    uint64_t prevSilentGadget = ioOffsets->silentGadgetFn;
    uint64_t prevZeroFloat = ioOffsets->zeroFloatGadgetFn;
    uint64_t prevOrigAim = ioOffsets->weaponOrigAimFn;
    uint32_t prevCurAmmo = ioOffsets->weaponCurAmmoOffset;
    uint32_t prevAmmoFree = ioOffsets->attrIsAmmoFreeOffset;
    uint8_t prevRelMode = ioOffsets->reloadScaleIsFdiv;
    uint64_t prevGvTi = ioOffsets->gameVarDefTiRVA;
    float prevGvLb = ioOffsets->gameVarFireIntervalLowerBound;
    float prevGvTd = ioOffsets->gameVarTakeDmgFireIntervalCheck;
    uint64_t prevVoidRet = ioOffsets->voidRetGadgetFn;
    uint64_t prevMmek1 = ioOffsets->mmekOrigScatterFn1;

    FFFloatHit candAttrFi1[16], candAttrFi2[16], candAttrFiSk[16], candAttrSc[16];
    int nCandAttrFi1 = 0, nCandAttrFi2 = 0, nCandAttrFiSk = 0, nCandAttrSc = 0;
    FFFloatHit candWpnFi[24], candWpnSc[24], candSubFi[16], candSubSc[16], candGfSc[16];
    int nCandWpnFi = 0, nCandWpnSc = 0, nCandSubFi = 0, nCandSubSc = 0, nCandGfSc = 0;

    FFFloatHit tmpHits[16];
    if (ioOffsets->attrFireIntervalCount == 0 || !ioOffsets->attrFireIntervalScaleOffset ||
        !ioOffsets->attrFireIntervalScaleTwoOffset || !ioOffsets->hasFullCombatTunings) {
        if (ioOffsets->fnAttrFireInterval1) {
            int n = FFExtractMethodFloatHitsFollowTail(ioOffsets->fnAttrFireInterval1, tmpHits, 16, NO);
            for (int i = 0; i < n; ++i) {
                if (tmpHits[i].parentOff == 0) {
                    FFAddUniqueFloatHit(candAttrFi1, &nCandAttrFi1, 16, 0, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
                }
            }
        }
        if (ioOffsets->fnAttrFireInterval1Set) {
            int n = FFExtractMethodFloatHitsFollowTailEx(ioOffsets->fnAttrFireInterval1Set, tmpHits, 16, NO, YES);
            for (int i = 0; i < n; ++i) {
                if (tmpHits[i].parentOff == 0) {
                    FFAddUniqueFloatHit(candAttrFi1, &nCandAttrFi1, 16, 0, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
                }
            }
        }
        if (ioOffsets->fnAttrFireInterval2) {
            int n = FFExtractMethodFloatHitsFollowTail(ioOffsets->fnAttrFireInterval2, tmpHits, 16, NO);
            for (int i = 0; i < n; ++i) {
                if (tmpHits[i].parentOff == 0) {
                    FFAddUniqueFloatHit(candAttrFi2, &nCandAttrFi2, 16, 0, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
                }
            }
        }
        if (ioOffsets->fnAttrFireIntervalSkill) {
            int n = FFExtractMethodFloatHitsFollowTail(ioOffsets->fnAttrFireIntervalSkill, tmpHits, 16, NO);
            for (int i = 0; i < n; ++i) {
                if (tmpHits[i].parentOff == 0) {
                    FFAddUniqueFloatHit(candAttrFiSk, &nCandAttrFiSk, 16, 0, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
                }
            }
        }
    }
    if (ioOffsets->attrScatterCount == 0 && ioOffsets->fnAttrScatterRate) {
        int n = FFExtractMethodFloatHitsFollowTail(ioOffsets->fnAttrScatterRate, tmpHits, 16, NO);
        for (int i = 0; i < n; ++i) {
            if (tmpHits[i].parentOff == 0) {
                FFAddUniqueFloatHit(candAttrSc, &nCandAttrSc, 16, 0, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
            }
        }
    }

    const uint64_t wpnFiFns[7] = {
        ioOffsets->fnWpnFireInterval1, ioOffsets->fnWpnFireInterval2,
        ioOffsets->fnBmpiFireInterval1, ioOffsets->fnBmpiFireInterval2,
        ioOffsets->fnJkcdFireInterval1, ioOffsets->fnJkcdFireInterval2,
        ioOffsets->fnCbepFireInterval1
    };
    for (int m = 0; m < 7; ++m) {
        uint64_t fn = wpnFiFns[m];
        if (!fn) continue;
        BOOL dupFn = NO;
        for (int p = 0; p < m; ++p) if (wpnFiFns[p] == fn) { dupFn = YES; break; }
        if (dupFn) continue;
        int n = FFExtractMethodFloatHitsFollowTail(fn, tmpHits, 16, NO);
        for (int i = 0; i < n; ++i) {
            if (tmpHits[i].parentOff == 0 && tmpHits[i].fieldOff >= 0x10 && tmpHits[i].fieldOff < 0x1200) {
                FFAddUniqueFloatHit(candWpnFi, &nCandWpnFi, 24, 0, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
            } else if (tmpHits[i].parentOff != 0 &&
                       (ioOffsets->weaponSubStatOffset == 0 || tmpHits[i].parentOff == ioOffsets->weaponSubStatOffset)) {
                FFAddUniqueFloatHit(candSubFi, &nCandSubFi, 16, tmpHits[i].parentOff, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
            }
        }
    }
    const uint64_t wpnScFns[6] = {
        ioOffsets->fnWpnScatter, ioOffsets->fnWpnScatter2, ioOffsets->fnWpnScatter3,
        ioOffsets->fnWpnScatter4, ioOffsets->fnBmpiScatter, ioOffsets->fnJkcdScatter
    };
    for (int m = 0; m < 6; ++m) {
        uint64_t fn = wpnScFns[m];
        if (!fn) continue;
        BOOL dupFn = NO;
        for (int p = 0; p < m; ++p) if (wpnScFns[p] == fn) { dupFn = YES; break; }
        if (dupFn) continue;
        int n = FFExtractMethodFloatHitsFollowTail(fn, tmpHits, 16, NO);
        for (int i = 0; i < n; ++i) {
            if (tmpHits[i].parentOff == 0 && tmpHits[i].fieldOff >= 0x10 && tmpHits[i].fieldOff < 0x1200) {
                FFAddUniqueFloatHit(candWpnSc, &nCandWpnSc, 24, 0, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
            } else if (tmpHits[i].parentOff != 0 && tmpHits[i].parentOff == ioOffsets->weaponGunFeelOffset) {
                FFAddUniqueFloatHit(candGfSc, &nCandGfSc, 16, tmpHits[i].parentOff, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
            } else if (tmpHits[i].parentOff != 0 &&
                       (ioOffsets->weaponSubStatOffset == 0 || tmpHits[i].parentOff == ioOffsets->weaponSubStatOffset)) {
                FFAddUniqueFloatHit(candSubSc, &nCandSubSc, 16, tmpHits[i].parentOff, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
            }
        }
    }
    if (ioOffsets->fnWpnGunFeelGetter) {
        uint32_t gfOff = FFExtractGetterFieldOffset(ioOffsets->fnWpnGunFeelGetter, NO, YES);
        if (gfOff >= 0x100 && gfOff < 0x1000) {
            ioOffsets->weaponGunFeelOffset = gfOff;
        }
    }

    BOOL needFnBackfill = (ioOffsets->fnAttrFireInterval1 == 0 ||
                           ioOffsets->fnAttrScatterRate == 0 ||
                           ioOffsets->fnWpnFireInterval1 == 0 ||
                           ioOffsets->fnCbepFireInterval1 == 0 ||
                           ioOffsets->fnWpnScatter2 == 0 ||
                           ioOffsets->fnWpnScatter3 == 0 ||
                           ioOffsets->fnWpnScatter4 == 0);
    BOOL needGunFeelScan = (ioOffsets->gunFeelRecoilCount == 0 && ioOffsets->gunFeelScatterCount == 0);
    static pid_t sLiveGvCheckedPID = -1;
    BOOL needLiveGvRefresh = (sLiveGvCheckedPID != procInfo->pid);
    BOOL needAttrValidation = (nCandAttrFi1 > 0 || nCandAttrFi2 > 0 || nCandAttrFiSk > 0 || nCandAttrSc > 0 ||
                               ioOffsets->attrFireIntervalCount == 0 || ioOffsets->attrScatterCount == 0 ||
                               ioOffsets->odcgFloatOffset == 0 ||
                               ioOffsets->attrReloadScaleOffset == 0 || ioOffsets->reloadScaleIsFdiv == 0 ||
                               ioOffsets->gameVarDefTiRVA == 0 || needLiveGvRefresh);
    BOOL needWpnValidation = (nCandWpnFi > 0 || nCandWpnSc > 0 || nCandSubFi > 0 || nCandSubSc > 0 || nCandGfSc > 0 ||
                              ioOffsets->weaponTypeInfoRVA == 0 ||
                              ioOffsets->weaponScatterCount == 0 || ioOffsets->weaponSubStatScatterCount == 0 ||
                              ioOffsets->silentGadgetFn == 0 || ioOffsets->zeroFloatGadgetFn == 0 ||
                              ioOffsets->voidRetGadgetFn == 0 || ioOffsets->mmekOrigScatterFn1 == 0 ||
                              ioOffsets->weaponOrigAimFn == 0 ||
                              ioOffsets->attrIsAmmoFreeOffset == 0 || ioOffsets->weaponCurAmmoOffset == 0);
    BOOL needMatchRetry = (!ioOffsets->hasMatchCollections);
    BOOL needCtx = (procInfo->globalMetadataAddr != 0 && procInfo->unityFrameworkBase != 0) &&
                   (needGunFeelScan || needFnBackfill || needAttrValidation || needWpnValidation || needMatchRetry);

    BOOL ctxOpened = NO;
    FFMachORanges mr = {0};
    FFIL2CPPContext ctx = {0};
    uint32_t attrTid = UINT32_MAX, weaponTid = UINT32_MAX, gunFeelTid = UINT32_MAX;
    uint32_t bmpiTid = UINT32_MAX, jkcdTid = UINT32_MAX, cbepTid = UINT32_MAX;
    uint32_t cadeTid = UINT32_MAX, apjfTid = UINT32_MAX;

    if (needCtx && FFParseMachORanges(procInfo->unityFrameworkBase, &mr) &&
        FFInitIL2CPPContext(procInfo, &mr, &ctx, nil)) {
        ctxOpened = YES;
        attrTid = (ioOffsets->resolvedAttrTid > 0 && ioOffsets->resolvedAttrTid < ctx.tdCount)
            ? ioOffsets->resolvedAttrTid : FFFindTypeDef(&ctx, "COW.GamePlay", "PlayerAttributes");
        weaponTid = (ioOffsets->resolvedWeaponTid > 0 && ioOffsets->resolvedWeaponTid < ctx.tdCount)
            ? ioOffsets->resolvedWeaponTid : FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "LLKBKJNHFAO");
        gunFeelTid = (ioOffsets->resolvedGunFeelTid > 0 && ioOffsets->resolvedGunFeelTid < ctx.tdCount)
            ? ioOffsets->resolvedGunFeelTid : FFFindTypeDefAnyNS(&ctx, "COW", "", "WeaponGunFeelProfileData");
        if (attrTid != UINT32_MAX) ioOffsets->resolvedAttrTid = attrTid;
        if (weaponTid != UINT32_MAX) ioOffsets->resolvedWeaponTid = weaponTid;
        if (gunFeelTid != UINT32_MAX) ioOffsets->resolvedGunFeelTid = gunFeelTid;

        if (needMatchRetry) {
            uint32_t playerTid = FFFindTypeDef(&ctx, "COW.GamePlay", "Player");
            uint32_t matchGameTid = FFFindTypeDef(&ctx, "COW", "MatchGame");
            uint32_t facadeTid = FFFindTypeDef(&ctx, "COW", "GameFacade");
            uint32_t matchTid = FFFindTypeDef(&ctx, "COW.GamePlay", "HGLGCJPLLHH");
            if (matchTid == UINT32_MAX && matchGameTid != UINT32_MAX) {
                uint32_t gmRet = FFFindACMethodReturnTypeIdx(&ctx, matchGameTid, "GetMatch", 0);
                if (gmRet != UINT32_MAX) matchTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, gmRet);
            }
            if (matchTid == UINT32_MAX && facadeTid != UINT32_MAX) {
                uint32_t cmRet = FFFindACMethodReturnTypeIdx(&ctx, facadeTid, "CurrentMatch", 0);
                if (cmRet != UINT32_MAX) matchTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, cmRet);
            }
            if (matchTid != UINT32_MAX && playerTid != UINT32_MAX &&
                FFDiscoverMatchPlayerCollections(&ctx, matchTid, playerTid, ioOffsets)) {
                ioOffsets->hasMatchCollections = YES;
            }
            if (!ioOffsets->hasMatchCollections && playerTid != UINT32_MAX) {
                uint32_t concreteMatchTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "HNKBFICMINM");
                if (concreteMatchTid != UINT32_MAX &&
                    FFDiscoverMatchPlayerCollections(&ctx, concreteMatchTid, playerTid, ioOffsets)) {
                    ioOffsets->hasMatchCollections = YES;
                }
            }
        }

        if (ioOffsets->weaponTypeInfoRVA != 0 &&
            !FFVerifyLiveTypeInfoExact(mr.ufBase, ioOffsets->weaponTypeInfoRVA,
                                       ioOffsets->il2cppClassNameOffset,
                                       "COW.GamePlay", "LLKBKJNHFAO")) {
            ioOffsets->weaponTypeInfoRVA = 0;
        }
        if (ioOffsets->weaponTypeInfoRVA == 0 || ioOffsets->playerActiveWeaponOffset == 0) {
            uint32_t playerTid = FFFindTypeDef(&ctx, "COW.GamePlay", "Player");
            if (playerTid != UINT32_MAX && ioOffsets->playerActiveWeaponOffset == 0) {
                uint32_t actWpnOff = FFFindFieldOffsetInType(&ctx, playerTid, "CEMHJOIHAHH", NULL);
                if (actWpnOff != UINT32_MAX && actWpnOff >= 0x100 && actWpnOff < 0x3800) {
                    ioOffsets->playerActiveWeaponOffset = actWpnOff;
                }
            }
            uint64_t wpnOnHandFn = (ioOffsets->weaponTypeInfoRVA == 0 && playerTid != UINT32_MAX)
                ? FFFindACMethodAddr(&ctx, mr.ufBase, playerTid, "GetWeaponOnHand", 0) : 0;
            if (wpnOnHandFn) {
                uint32_t wIns[96] = {0};
                uint32_t wCnt = FFReadReloadProbeInsns(wpnOnHandFn, wIns, 96U, NULL);
                if (wCnt > 0) {
                    uint64_t regSlot[32] = {0}, regClsSlot[32] = {0};
                    for (uint32_t wi = 0; wi + 1 < wCnt; ++wi) {
                        uint32_t wiCur = wIns[wi];
                        uint64_t tiSlot = 0;
                        uint32_t reg = 0;
                        if (FFDecodeADRPAdd(wpnOnHandFn + (uint64_t)wi * 4ULL, wiCur, wIns[wi + 1], &tiSlot, &reg) &&
                            tiSlot >= mr.dataStart && reg < 31) {
                            regSlot[reg] = tiSlot; regClsSlot[reg] = 0;
                        }
                        if ((wiCur & 0xfc000000U) == 0x94000000U) {
                            for (int r = 0; r <= 17; ++r) { regSlot[r] = 0; regClsSlot[r] = 0; }
                        }
                        if ((wiCur & 0xffc00000U) == 0xf9400000U) {
                            uint32_t rd = wiCur & 0x1fU, rn = (wiCur >> 5) & 0x1fU;
                            uint32_t imm = ((wiCur >> 10) & 0xfffU) * 8U;
                            if (imm == 0 && rd < 31 && rn < 31 && regSlot[rn] >= mr.dataStart) regClsSlot[rd] = regSlot[rn];
                        }
                        if ((wiCur & 0xffc00000U) == 0x39400000U && ((wiCur >> 10) & 0xfffU) == 0x130U) {
                            uint32_t clsReg = (wiCur >> 5) & 0x1fU;
                            if (clsReg < 31 && regClsSlot[clsReg] >= mr.dataStart) {
                                uint64_t candRVA = regClsSlot[clsReg] - mr.ufBase;
                                if (candRVA != ioOffsets->playerTypeInfoRVA &&
                                    FFVerifyLiveTypeInfoExact(mr.ufBase, candRVA, ioOffsets->il2cppClassNameOffset,
                                                              "COW.GamePlay", "LLKBKJNHFAO")) {
                                    ioOffsets->weaponTypeInfoRVA = candRVA;
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }

        if (needFnBackfill || needWpnValidation) {
            bmpiTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "BMPIOKOEOKK");
            jkcdTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "JKCDOBEMEAN");
            cbepTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "CBEPKAHGBFJ");
            cadeTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "CADEFBGCPFE");
            apjfTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "APJFAEELCKH");
        }

        if (attrTid != UINT32_MAX && ioOffsets->odcgFloatOffset == 0) {
            FFResolveODCGFields(&ctx, &mr, attrTid, ioOffsets, logger);
        }

        if (needFnBackfill) {
            if (attrTid != UINT32_MAX) {
                if (!ioOffsets->fnAttrFireInterval1)
                    ioOffsets->fnAttrFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "get_FireIntervalScale", 0);
                if (!ioOffsets->fnAttrFireInterval1Set)
                    ioOffsets->fnAttrFireInterval1Set = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "set_FireIntervalScale", 1);
                if (!ioOffsets->fnAttrFireInterval2)
                    ioOffsets->fnAttrFireInterval2 = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "get_FireIntervalScaleTwo", 0);
                if (!ioOffsets->fnAttrFireIntervalSkill)
                    ioOffsets->fnAttrFireIntervalSkill = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "get_FireIntervalScaleSkill", 0);
                if (!ioOffsets->fnAttrScatterRate)
                    ioOffsets->fnAttrScatterRate = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "GetScatterRate", 0);

                if (nCandAttrFi1 == 0 && ioOffsets->fnAttrFireInterval1) {
                    int n = FFExtractMethodFloatHitsFollowTail(ioOffsets->fnAttrFireInterval1, tmpHits, 16, NO);
                    FFAppendUniqueFloatHits(candAttrFi1, &nCandAttrFi1, 16, tmpHits, n);
                }
                if (nCandAttrFi2 == 0 && ioOffsets->fnAttrFireInterval2) {
                    int n = FFExtractMethodFloatHitsFollowTail(ioOffsets->fnAttrFireInterval2, tmpHits, 16, NO);
                    FFAppendUniqueFloatHits(candAttrFi2, &nCandAttrFi2, 16, tmpHits, n);
                }
                if (nCandAttrSc == 0 && ioOffsets->fnAttrScatterRate) {
                    int n = FFExtractMethodFloatHitsFollowTail(ioOffsets->fnAttrScatterRate, tmpHits, 16, NO);
                    FFAppendUniqueFloatHits(candAttrSc, &nCandAttrSc, 16, tmpHits, n);
                }
            }
            if (weaponTid != UINT32_MAX) {
                if (!ioOffsets->fnWpnFireInterval1) ioOffsets->fnWpnFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "LFPFBFJBDIP", 0);
                if (!ioOffsets->fnWpnFireInterval2) ioOffsets->fnWpnFireInterval2 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "GMPHCAKHNFK", 0);
                if (!ioOffsets->fnWpnScatter)       ioOffsets->fnWpnScatter = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "KGLCPMPEILO", 0);
                if (!ioOffsets->fnWpnScatter2)      ioOffsets->fnWpnScatter2 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "IKMJNIOMNGF", 2);
                if (!ioOffsets->fnWpnScatter3)      ioOffsets->fnWpnScatter3 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "IAAJBIOHJBG", 1);
                if (!ioOffsets->fnWpnScatter4)      ioOffsets->fnWpnScatter4 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "LOEJLCIIFJO", 0);
                if (!ioOffsets->fnWpnGunFeelGetter) ioOffsets->fnWpnGunFeelGetter = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "LCIEDDAOEIC", 0);
            }
            if (bmpiTid != UINT32_MAX) {
                if (!ioOffsets->fnBmpiFireInterval1) ioOffsets->fnBmpiFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, bmpiTid, "LFPFBFJBDIP", 0);
                if (!ioOffsets->fnBmpiFireInterval2) ioOffsets->fnBmpiFireInterval2 = FFFindACMethodAddr(&ctx, mr.ufBase, bmpiTid, "GMPHCAKHNFK", 0);
                if (!ioOffsets->fnBmpiScatter)       ioOffsets->fnBmpiScatter = FFFindACMethodAddr(&ctx, mr.ufBase, bmpiTid, "KGLCPMPEILO", 0);
            }
            if (jkcdTid != UINT32_MAX) {
                if (!ioOffsets->fnJkcdFireInterval1) ioOffsets->fnJkcdFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, jkcdTid, "LFPFBFJBDIP", 0);
                if (!ioOffsets->fnJkcdFireInterval2) ioOffsets->fnJkcdFireInterval2 = FFFindACMethodAddr(&ctx, mr.ufBase, jkcdTid, "GMPHCAKHNFK", 0);
                if (!ioOffsets->fnJkcdScatter)       ioOffsets->fnJkcdScatter = FFFindACMethodAddr(&ctx, mr.ufBase, jkcdTid, "KGLCPMPEILO", 0);
            }
            if (cbepTid != UINT32_MAX && !ioOffsets->fnCbepFireInterval1) {
                ioOffsets->fnCbepFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, cbepTid, "LFPFBFJBDIP", 0);
                if (ioOffsets->fnCbepFireInterval1) {
                    int n = FFExtractMethodFloatHitsFollowTail(ioOffsets->fnCbepFireInterval1, tmpHits, 16, NO);
                    for (int i = 0; i < n; ++i) {
                        if (tmpHits[i].parentOff == 0 && tmpHits[i].fieldOff >= 0x10 && tmpHits[i].fieldOff < 0x1200) {
                            FFAddUniqueFloatHit(candWpnFi, &nCandWpnFi, 24, 0, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
                        } else if (tmpHits[i].parentOff != 0 &&
                                   (ioOffsets->weaponSubStatOffset == 0 || tmpHits[i].parentOff == ioOffsets->weaponSubStatOffset)) {
                            FFAddUniqueFloatHit(candSubFi, &nCandSubFi, 16, tmpHits[i].parentOff, tmpHits[i].fieldOff, tmpHits[i].fromFloatReg);
                        }
                    }
                }
            }
        }

        if (attrTid != UINT32_MAX && (ioOffsets->attrFireIntervalCount == 0 || ioOffsets->attrScatterCount == 0)) {
            static const char *const kFiNeedles[] = {"fireinterval", "firerate", "shootspeed", "intervalscale", "firespeed"};
            static const char *const kScNeedles[] = {"scatter", "spread", "accuracy", "deviation", "bloom"};
            static const char *const kExNeedles[] = {"recover", "reset", "threshold", "lowerbound", "upperbound", "maxscale"};
            if (ioOffsets->attrFireIntervalCount == 0) {
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, attrTid, kFiNeedles, 5, kExNeedles, 6,
                                                 ioOffsets->attrFireIntervalOffsets, &ioOffsets->attrFireIntervalCount);
            }
            if (ioOffsets->attrScatterCount == 0) {
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, attrTid, kScNeedles, 5, kExNeedles, 6,
                                                 ioOffsets->attrScatterOffsets, &ioOffsets->attrScatterCount);
            }
        }

        if (ioOffsets->gunFeelRecoilCount == 0 && gunFeelTid != UINT32_MAX) {
            static const char *const kGfRcNeedles[] = {"recoil", "kick", "shake", "climb", "pitch", "yaw", "spring", "punch", "cam"};
            static const char *const kGfScNeedles[] = {"scatter", "spread", "accuracy", "bloom", "deviation"};
            static const char *const kGfExNeedles[] = {"recover", "reset", "speed", "time", "duration", "damp", "cool", "limit", "threshold"};
            FFScanMatchingTuningFieldsAndMethods(&ctx, mr.ufBase, gunFeelTid, kGfRcNeedles, 9, kGfExNeedles, 9, YES,
                                                 ioOffsets->gunFeelRecoilOffsets, &ioOffsets->gunFeelRecoilCount);
            FFScanMatchingTuningFieldsAndMethods(&ctx, mr.ufBase, gunFeelTid, kGfScNeedles, 5, kGfExNeedles, 9, NO,
                                                 ioOffsets->gunFeelScatterOffsets, &ioOffsets->gunFeelScatterCount);
        }
        static pid_t sSilentOncePID = -1;
        static uint64_t sSilentOnceUF = 0;
        BOOL needSilentScanOnce = (sSilentOncePID != procInfo->pid || sSilentOnceUF != mr.ufBase);
        if (needSilentScanOnce || ioOffsets->silentGadgetFn == 0 ||
            ioOffsets->zeroFloatGadgetFn == 0 ||
            ioOffsets->voidRetGadgetFn == 0 || ioOffsets->weaponOrigAimFn == 0 ||
            ioOffsets->attrIsAmmoFreeOffset == 0 || ioOffsets->weaponCurAmmoOffset == 0) {
            sSilentOncePID = procInfo->pid;
            sSilentOnceUF = mr.ufBase;
            FFResolveSilentAimAndAmmoOffsets(&ctx, &mr, attrTid, weaponTid, bmpiTid, jkcdTid, cbepTid, ioOffsets, logger);
        }
        uint32_t nlhfTid = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "NLHFMKODIGB");
        uint32_t playerTid = FFFindTypeDef(&ctx, "COW.GamePlay", "Player");
        FFResolveExtraScatterOffsets(&ctx, &mr, attrTid, weaponTid, bmpiTid, jkcdTid, cbepTid, cadeTid, apjfTid, nlhfTid, gunFeelTid, ioOffsets);
        FFResolveReloadAndGameVar(&ctx, &mr, playerTid, weaponTid, bmpiTid, attrTid, ioOffsets, logger);
        sLiveGvCheckedPID = procInfo->pid;
    }

    // Apply validated candidates (true get_FireIntervalScale() overrides fallback scan offset cleanly)
    BOOL resolvedTrueFi1 = NO;
    for (int i = 0; i < nCandAttrFi1; ++i) {
        if (candAttrFi1[i].parentOff != 0) continue;
        BOOL ok = (ctxOpened && attrTid != UINT32_MAX)
            ? FFIsTypeFieldWithTType(&ctx, attrTid, candAttrFi1[i].fieldOff, 0x0cU)
            : candAttrFi1[i].fromFloatReg;
        if (ok) {
            if (!resolvedTrueFi1) {
                ioOffsets->attrFireIntervalScaleOffset = candAttrFi1[i].fieldOff;
                resolvedTrueFi1 = YES;
            }
            FFAddUniqueTuningOff(ioOffsets->attrFireIntervalOffsets, &ioOffsets->attrFireIntervalCount, candAttrFi1[i].fieldOff);
        }
    }
    BOOL resolvedTrueFi2 = NO;
    for (int i = 0; i < nCandAttrFi2; ++i) {
        if (candAttrFi2[i].parentOff != 0) continue;
        BOOL ok = (ctxOpened && attrTid != UINT32_MAX)
            ? FFIsTypeFieldWithTType(&ctx, attrTid, candAttrFi2[i].fieldOff, 0x0cU)
            : candAttrFi2[i].fromFloatReg;
        if (ok) {
            if (!resolvedTrueFi2) {
                ioOffsets->attrFireIntervalScaleTwoOffset = candAttrFi2[i].fieldOff;
                resolvedTrueFi2 = YES;
            }
            FFAddUniqueTuningOff(ioOffsets->attrFireIntervalOffsets, &ioOffsets->attrFireIntervalCount, candAttrFi2[i].fieldOff);
        }
    }
    for (int i = 0; i < nCandAttrFiSk; ++i) {
        if (candAttrFiSk[i].parentOff != 0) continue;
        BOOL ok = (ctxOpened && attrTid != UINT32_MAX)
            ? FFIsTypeFieldWithTType(&ctx, attrTid, candAttrFiSk[i].fieldOff, 0x0cU)
            : candAttrFiSk[i].fromFloatReg;
        if (ok) {
            FFAddUniqueTuningOff(ioOffsets->attrFireIntervalOffsets, &ioOffsets->attrFireIntervalCount, candAttrFiSk[i].fieldOff);
        }
    }
    for (int i = 0; i < nCandAttrSc; ++i) {
        if (candAttrSc[i].parentOff != 0) continue;
        BOOL ok = (ctxOpened && attrTid != UINT32_MAX)
            ? FFIsTypeFieldWithTType(&ctx, attrTid, candAttrSc[i].fieldOff, 0x0cU)
            : candAttrSc[i].fromFloatReg;
        if (ok) {
            if (!ioOffsets->attrScatterRateOffset) ioOffsets->attrScatterRateOffset = candAttrSc[i].fieldOff;
            FFAddUniqueTuningOff(ioOffsets->attrScatterOffsets, &ioOffsets->attrScatterCount, candAttrSc[i].fieldOff);
        }
    }
    if (!ioOffsets->attrFireIntervalScaleOffset && ioOffsets->attrFireIntervalCount > 0) {
        ioOffsets->attrFireIntervalScaleOffset = ioOffsets->attrFireIntervalOffsets[0];
    }
    if (!ioOffsets->attrFireIntervalScaleTwoOffset && ioOffsets->attrFireIntervalCount > 1) {
        ioOffsets->attrFireIntervalScaleTwoOffset = ioOffsets->attrFireIntervalOffsets[1];
    }
    if (!ioOffsets->attrScatterRateOffset && ioOffsets->attrScatterCount > 0) {
        ioOffsets->attrScatterRateOffset = ioOffsets->attrScatterOffsets[0];
    }

    uint32_t wpnCheckTids[9] = {weaponTid, bmpiTid, jkcdTid, cbepTid, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX, UINT32_MAX};
    int wpnTidCnt = 4;
    uint32_t subCheckTids[3] = {cadeTid, apjfTid, UINT32_MAX};
    if (ctxOpened) {
        uint32_t pAiam = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "AIAMHLHALBL");
        uint32_t pFkhk = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "FKHKILGCKEJ");
        uint32_t pKaol = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "KAOLADGABLG");
        uint32_t pJac  = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "JACJIOEPELH");
        uint32_t pIlg  = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "ILGOMFHNHAE");
        uint32_t pNlhf = FFFindTypeDefAnyNS(&ctx, "COW.GamePlay", "", "NLHFMKODIGB");
        if (pAiam != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = pAiam;
        if (pFkhk != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = pFkhk;
        if (pKaol != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = pKaol;
        if (pJac  != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = pJac;
        if (pIlg  != UINT32_MAX) wpnCheckTids[wpnTidCnt++] = pIlg;
        subCheckTids[2] = pNlhf;
    }
    for (int i = 0; i < nCandWpnFi; ++i) {
        BOOL ok = NO;
        if (ctxOpened) {
            for (int ti = 0; ti < wpnTidCnt; ++ti) {
                if (wpnCheckTids[ti] != UINT32_MAX && FFIsTypeFieldWithTType(&ctx, wpnCheckTids[ti], candWpnFi[i].fieldOff, 0x0cU)) {
                    ok = YES; break;
                }
            }
        } else {
            ok = candWpnFi[i].fromFloatReg;
        }
        if (ok) {
            FFAddUniqueTuningOff(ioOffsets->weaponFireIntervalOffsets, &ioOffsets->weaponFireIntervalCount, candWpnFi[i].fieldOff);
        }
    }
    for (int i = 0; i < nCandWpnSc; ++i) {
        BOOL ok = NO;
        if (ctxOpened) {
            for (int ti = 0; ti < wpnTidCnt; ++ti) {
                if (wpnCheckTids[ti] != UINT32_MAX && FFIsTypeFieldWithTType(&ctx, wpnCheckTids[ti], candWpnSc[i].fieldOff, 0x0cU)) {
                    ok = YES; break;
                }
            }
        } else {
            ok = candWpnSc[i].fromFloatReg;
        }
        if (ok) {
            FFAddUniqueTuningOff(ioOffsets->weaponScatterOffsets, &ioOffsets->weaponScatterCount, candWpnSc[i].fieldOff);
        }
    }
    for (int i = 0; i < nCandGfSc; ++i) {
        BOOL ok = (ctxOpened && gunFeelTid != UINT32_MAX)
            ? FFIsTypeFieldWithTType(&ctx, gunFeelTid, candGfSc[i].fieldOff, 0x0cU)
            : candGfSc[i].fromFloatReg;
        if (ok) {
            FFAddUniqueTuningOff(ioOffsets->gunFeelScatterOffsets, &ioOffsets->gunFeelScatterCount, candGfSc[i].fieldOff);
        }
    }
    if (nCandSubFi > 0) {
        for (int i = 0; i < nCandSubFi; ++i) {
            BOOL ok = NO;
            if (ctxOpened) {
                for (int si = 0; si < 3; ++si) {
                    if (subCheckTids[si] != UINT32_MAX && FFIsTypeFieldWithTType(&ctx, subCheckTids[si], candSubFi[i].fieldOff, 0x0cU)) {
                        ok = YES; break;
                    }
                }
            } else {
                ok = candSubFi[i].fromFloatReg;
            }
            if (ok) {
                FFAddUniqueTuningOff(ioOffsets->weaponSubStatFloatOffsets, &ioOffsets->weaponSubStatFloatCount, candSubFi[i].fieldOff);
            }
        }
    }
    for (int i = 0; i < nCandSubSc; ++i) {
        BOOL ok = NO;
        if (ctxOpened) {
            for (int si = 0; si < 3; ++si) {
                if (subCheckTids[si] != UINT32_MAX && FFIsTypeFieldWithTType(&ctx, subCheckTids[si], candSubSc[i].fieldOff, 0x0cU)) {
                    ok = YES; break;
                }
            }
        } else {
            ok = candSubSc[i].fromFloatReg;
        }
        if (ok) {
            FFAddUniqueTuningOff(ioOffsets->weaponSubStatScatterOffsets, &ioOffsets->weaponSubStatScatterCount, candSubSc[i].fieldOff);
        }
    }

    if (ctxOpened) {
        FFFreeIL2CPPContext(&ctx);
    }

    ioOffsets->hasGunFeelTunings = (ioOffsets->gunFeelRecoilCount > 0 || ioOffsets->gunFeelScatterCount > 0);
    if (!ioOffsets->completeDynamic &&
        ioOffsets->hasCoreTypeDefs && ioOffsets->hasMatchCollections &&
        ioOffsets->hasVerifiedTypeInfos && ioOffsets->hasGunFeelTunings &&
        ioOffsets->playerLastUpdateAimingTimeOffset && ioOffsets->playerAimAdjustWaitFlagOffset &&
        ioOffsets->playerForceUpdateAimingFlagOffset && ioOffsets->weaponHitInfoOffset &&
        ioOffsets->bmpiUseLastAimOffset && ioOffsets->weaponTssFireIntervalOffset &&
        ioOffsets->weaponTssScatterOffset && ioOffsets->weaponSubStatOffset &&
        ioOffsets->weaponSubStatFloatCount > 0 && ioOffsets->weaponGunFeelOffset) {
        ioOffsets->completeDynamic = YES;
    }

    uint32_t newAttrs = ioOffsets->attrFireIntervalCount + ioOffsets->attrScatterCount + ioOffsets->attrScatterObjCount;
    uint32_t newWpn = ioOffsets->weaponFireIntervalCount + ioOffsets->weaponScatterCount + ioOffsets->weaponSubStatScatterCount;
    uint32_t newGf = ioOffsets->gunFeelRecoilCount + ioOffsets->gunFeelScatterCount;
    uint32_t newSub0 = ioOffsets->weaponSubStatFloatCount > 0 ? ioOffsets->weaponSubStatFloatOffsets[0] : 0;
    BOOL changed = (newAttrs != prevAttrs) || (newWpn != prevWpn) || (newGf != prevGf) ||
                   (ioOffsets->weaponGunFeelOffset != prevGfOff) ||
                   (ioOffsets->weaponSubStatFloatCount != prevSubCnt) || (newSub0 != prevSub0) ||
                   (ioOffsets->silentGadgetFn != prevSilentGadget) ||
                   (ioOffsets->zeroFloatGadgetFn != prevZeroFloat) ||
                   (ioOffsets->voidRetGadgetFn != prevVoidRet) ||
                   (ioOffsets->mmekOrigScatterFn1 != prevMmek1) ||
                   (ioOffsets->weaponOrigAimFn != prevOrigAim) ||
                   (ioOffsets->weaponCurAmmoOffset != prevCurAmmo) ||
                   (ioOffsets->attrIsAmmoFreeOffset != prevAmmoFree) ||
                   (ioOffsets->reloadScaleIsFdiv != prevRelMode) ||
                   (ioOffsets->gameVarDefTiRVA != prevGvTi) ||
                   (fabsf(ioOffsets->gameVarFireIntervalLowerBound - prevGvLb) > 0.001f) ||
                   (fabsf(ioOffsets->gameVarTakeDmgFireIntervalCheck - prevGvTd) > 0.001f);

    BOOL hasAttrs = (ioOffsets->attrFireIntervalCount > 0 && (ioOffsets->attrScatterCount > 0 || ioOffsets->attrScatterObjCount > 0));
    BOOL hasWpn = (ioOffsets->weaponFireIntervalCount > 0 || ioOffsets->weaponScatterCount > 0 || ioOffsets->weaponSubStatScatterCount > 0);
    ioOffsets->hasFullCombatTunings = (ioOffsets->completeDynamic && hasAttrs && hasWpn && ioOffsets->hasGunFeelTunings);
    if (ioOffsets->hasFullCombatTunings) {
        ioOffsets->resolvedSourceSummary = @"Động (Full)";
    } else if (ioOffsets->completeDynamic) {
        ioOffsets->resolvedSourceSummary = @"Động";
    }

    // Track method page residency bitmask so probe attempts emit a clean diagnostic line on residency/status changes
    const uint64_t probeFns[9] = {
        ioOffsets->fnAttrFireInterval1,
        ioOffsets->fnAttrFireInterval2,
        ioOffsets->fnAttrScatterRate,
        ioOffsets->fnWpnFireInterval1,
        ioOffsets->fnWpnScatter,
        ioOffsets->fnWpnGunFeelGetter,
        ioOffsets->fnBmpiFireInterval1,
        ioOffsets->fnJkcdFireInterval1,
        ioOffsets->fnCbepFireInterval1
    };
    uint32_t resMask = 0;
    for (int i = 0; i < 9; ++i) {
        uint32_t insn0 = 0;
        if (probeFns[i] && FFProcMemRead(probeFns[i], &insn0, sizeof(insn0))) {
            resMask |= (1U << i);
        }
    }
    static pid_t sLastDiagPID = -1;
    static uint32_t sLastResMask = UINT32_MAX;
    static uint32_t sLastDiagCounts = UINT32_MAX;
    uint32_t diagCounts = (newAttrs & 0xffU) | ((newWpn & 0xffU) << 8) |
                          ((ioOffsets->gunFeelRecoilCount & 0xffU) << 16) |
                          ((ioOffsets->weaponSubStatFloatCount & 0xfU) << 24) |
                          ((ioOffsets->hasMatchCollections ? 1U : 0U) << 27) |
                          ((ioOffsets->hasFullCombatTunings ? 1U : 0U) << 28) |
                          ((ioOffsets->completeDynamic ? 1U : 0U) << 29);
    if (changed || sLastDiagPID != procInfo->pid || sLastResMask != resMask || sLastDiagCounts != diagCounts) {
        sLastDiagPID = procInfo->pid;
        sLastResMask = resMask;
        sLastDiagCounts = diagCounts;
        FFLog(logger, @"[CombatProbe] res=0x%03x attr(%u/%u odcg=%u@%#x) wpn(%u/%u) sub(%u:%#x/%u) gf(%u/%u off=%#x) ammo=%#x/%#x rel=%u@%#x gv=%.2f/%.2f voff=%#x gdt=%u:%#x zfg=%#llx vrg=%#llx cols=%d comp=%d full=%d",
              resMask,
              ioOffsets->attrFireIntervalCount, ioOffsets->attrScatterCount,
              ioOffsets->attrScatterObjCount, ioOffsets->odcgFloatOffset,
              ioOffsets->weaponFireIntervalCount, ioOffsets->weaponScatterCount,
              ioOffsets->weaponSubStatFloatCount, newSub0, ioOffsets->weaponSubStatScatterCount,
              ioOffsets->gunFeelRecoilCount, ioOffsets->gunFeelScatterCount,
              ioOffsets->weaponGunFeelOffset,
              ioOffsets->attrIsAmmoFreeOffset, ioOffsets->weaponCurAmmoOffset,
              (unsigned)ioOffsets->reloadScaleIsFdiv, ioOffsets->attrReloadScaleOffset,
              ioOffsets->gameVarFireIntervalLowerBound,
              ioOffsets->gameVarTakeDmgFireIntervalCheck,
              ioOffsets->weaponAimVtableOffset,
              (unsigned)ioOffsets->silentGadgetMode, ioOffsets->silentGadgetVecOff,
              ioOffsets->zeroFloatGadgetFn, ioOffsets->voidRetGadgetFn,
              ioOffsets->hasMatchCollections ? 1 : 0,
              ioOffsets->completeDynamic ? 1 : 0,
              ioOffsets->hasFullCombatTunings ? 1 : 0);
    }

    if (changed && ioOffsets->completeDynamic && procInfo->hasUUID &&
        ioOffsets->silentGadgetFn != 0 && ioOffsets->zeroFloatGadgetFn != 0 &&
        ioOffsets->voidRetGadgetFn != 0 && ioOffsets->attrIsAmmoFreeOffset != 0 &&
        ioOffsets->weaponCurAmmoOffset != 0 && ioOffsets->gameVarDefTiRVA != 0) {
        FFSaveCachedOffsets(procInfo->unityFrameworkUUID, procInfo->unityFrameworkBase, ioOffsets);
    }
    return changed;
}
