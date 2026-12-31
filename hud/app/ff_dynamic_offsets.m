#import "ff_dynamic_offsets.h"
#import <mach-o/loader.h>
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
    o->matchPlayerDictOffsets[3] = 0x148;      o->matchPlayerDictEntryStrides[3] = 0x18; o->matchPlayerDictValueOffsets[3] = 0x10;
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
    o->playerItemMgrOffset = 0x7c0;
    o->uchRawDataCacheOffset = 0x28;
    o->uchCachedButtonsOffset = 0xd0;
    o->vbLastPressedFrameOffset = 0x1c;
    o->vbReleasedFrameOffset = 0x20;
    o->vbPressedOffset = 0x24;
    o->itemMgrMainItemOffset = 0xa0;
    o->itemMgrAltItemOffset = 0xa8;
    o->itemMgrUseAltFlagOffset = 0x160;
    o->weaponStateMgrOffset = 0x90;
    o->weaponStateCurFiringOffset = 0x20;
    o->weaponIsSightingOffset = 0x748;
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
    o->playerAuxAimInfoOffset = 0xf20;
    o->playerLastAimAdjustedOffset = 0xf28;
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
    o->playerRecoilTimer1Offset = 0x113c;
    o->playerRecoilTimer2Offset = 0x114c;
}

#pragma mark - Mach-O & ARM64 Decoding Helpers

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
    if (!FFProcMemRead(ufBase, &hdr, sizeof(hdr)) || hdr.magic != MH_MAGIC_64) {
        FFProcMemFlushTLB();
        if (!FFProcMemRead(ufBase, &hdr, sizeof(hdr)) || hdr.magic != MH_MAGIC_64) return NO;
    }
    if (hdr.sizeofcmds == 0 || hdr.sizeofcmds > 65536) return NO;
    uint8_t *cmds = calloc(1, hdr.sizeofcmds);
    if (!cmds) return NO;
    BOOL ok = FFProcMemRead(ufBase + sizeof(hdr), cmds, hdr.sizeofcmds);
    if (!ok) {
        // Fallback: read load commands in 4KB page-safe slices if a tail page isn't faulted yet
        ok = YES;
        for (uint32_t chunk = 0; chunk < hdr.sizeofcmds; chunk += 0x1000U) {
            size_t len = MIN((size_t)0x1000U, (size_t)(hdr.sizeofcmds - chunk));
            if (!FFProcMemRead(ufBase + sizeof(hdr) + chunk, cmds + chunk, len)) {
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
        if (!FFProcMemRead(sliceStart, buf + overlap, toRead)) {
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
        if (!FFProcMemRead(sliceStart, buf, toRead)) continue;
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

static int FFExtractMethodFloatOffsetsImpl(uint64_t fnAddr, uint32_t *outOffs, int maxOut, BOOL floatRegsOnly) {
    if (!fnAddr || !outOffs || maxOut <= 0) return 0;
    uint32_t insns[240] = {0};
    BOOL ok = FFProcMemRead(fnAddr, insns, 80 * sizeof(uint32_t));
    if (!ok) return 0;
    (void)FFProcMemRead(fnAddr + 80 * sizeof(uint32_t), insns + 80, 80 * sizeof(uint32_t));
    (void)FFProcMemRead(fnAddr + 160 * sizeof(uint32_t), insns + 160, 80 * sizeof(uint32_t));

    int count = 0;
    int maxBranchIdx = 0;
    uint32_t thisMask = (1U << 0); // x0 = this
    uint32_t regBaseOff[32] = {0};
    for (int i = 0; i < 240 && count < maxOut; ++i) {
        uint32_t ins = insns[i];
        if (ins == 0) {
            if (i > maxBranchIdx) break;
            continue;
        }
        // ret: stop once past all observed intra-function forward branch targets
        if (ins == 0xd65f03c0U) {
            if (i >= maxBranchIdx) break;
            continue;
        }
        // Stop if we entered another function's stack prologue after our branches finished
        if (i >= 4 && i > maxBranchIdx &&
            ((ins & 0xff8003ffU) == 0xd10003ffU || (ins & 0xffc07fffU) == 0xa9807bfdU)) {
            break;
        }
        // Track forward intra-function branches so early-return IFix/null guards don't truncate scan
        if ((ins & 0xfc000000U) == 0x14000000U) {
            int32_t imm26 = (int32_t)(ins & 0x03ffffffU);
            if (imm26 & 0x02000000) imm26 -= 0x04000000;
            int tgt = i + imm26;
            if (imm26 > 0 && tgt < 240 && tgt > maxBranchIdx) maxBranchIdx = tgt;
            continue;
        }
        if ((ins & 0xff000010U) == 0x54000000U || (ins & 0x7e000000U) == 0x34000000U) {
            int32_t imm19 = (int32_t)((ins >> 5) & 0x7ffffU);
            if (imm19 & 0x40000) imm19 -= 0x80000;
            int tgt = i + imm19;
            if (imm19 > 0 && tgt < 240 && tgt > maxBranchIdx) maxBranchIdx = tgt;
            continue;
        }
        if ((ins & 0x7e000000U) == 0x36000000U) {
            int32_t imm14 = (int32_t)((ins >> 5) & 0x3fffU);
            if (imm14 & 0x2000) imm14 -= 0x4000;
            int tgt = i + imm14;
            if (imm14 > 0 && tgt < 240 && tgt > maxBranchIdx) maxBranchIdx = tgt;
            continue;
        }
        // mov xD, xM (ORR xD, xzr, xM => 0xaa0003e0)
        if ((ins & 0xffe0ffe0U) == 0xaa0003e0U) {
            uint32_t rd = ins & 0x1fU;
            uint32_t rm = (ins >> 16) & 0x1fU;
            if (rd < 31) {
                if (rm < 31 && (thisMask & (1U << rm))) {
                    thisMask |= (1U << rd);
                    regBaseOff[rd] = regBaseOff[rm];
                } else {
                    thisMask &= ~(1U << rd);
                    regBaseOff[rd] = 0;
                }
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
                if (rn < 31 && (thisMask & (1U << rn)) && sh <= 1U) {
                    thisMask |= (1U << rd);
                    regBaseOff[rd] = regBaseOff[rn] + (imm12 << (sh ? 12U : 0U));
                } else {
                    thisMask &= ~(1U << rd);
                    regBaseOff[rd] = 0;
                }
            }
            continue;
        }
        // bl clears caller-saved x0..x18
        if ((ins & 0xfc000000U) == 0x94000000U) {
            thisMask &= ~0x0007ffffU;
            for (int r = 0; r <= 18; ++r) regBaseOff[r] = 0;
            continue;
        }
        // adrp/adr or movn/movz/movk overwrite rd
        if ((ins & 0x1f000000U) == 0x10000000U || (ins & 0x1f800000U) == 0x12800000U) {
            uint32_t rd = ins & 0x1fU;
            if (rd < 31) {
                thisMask &= ~(1U << rd);
                regBaseOff[rd] = 0;
            }
            continue;
        }
        // ldr/str sN, [xBase, #imm12*4]
        if ((ins & 0xffc00000U) == 0xbd400000U || (ins & 0xffc00000U) == 0xbd000000U) {
            uint32_t rn = (ins >> 5) & 0x1fU;
            if (rn < 31 && ((thisMask & (1U << rn)) || (i < 6 && rn == 0))) {
                uint32_t off = regBaseOff[rn] + ((ins >> 10) & 0xfffU) * 4U;
                if (off >= 0x10 && off < 0x4000) {
                    FFAddUniqueU32Local(outOffs, &count, maxOut, off);
                }
            }
            continue;
        }
        // ldp/stp sA, sB, [xBase, #simm7*4] (opc=00, V=1)
        if ((ins & 0xfe400000U) == 0x2d400000U || (ins & 0xfe400000U) == 0x2d000000U) {
            uint32_t rn = (ins >> 5) & 0x1fU;
            if (rn < 31 && (thisMask & (1U << rn))) {
                int32_t imm7 = (int32_t)((ins >> 15) & 0x7fU);
                if (imm7 & 0x40) imm7 -= 0x80;
                if (imm7 >= 0) {
                    uint32_t off = regBaseOff[rn] + (uint32_t)imm7 * 4U;
                    if (off >= 0x10 && off < 0x4000) {
                        FFAddUniqueU32Local(outOffs, &count, maxOut, off);
                        FFAddUniqueU32Local(outOffs, &count, maxOut, off + 4U);
                    }
                }
            }
            continue;
        }
        // ldur/stur sN, [xBase, #simm9]
        if ((ins & 0xffe00c00U) == 0xbc400000U || (ins & 0xffe00c00U) == 0xbc000000U) {
            uint32_t rn = (ins >> 5) & 0x1fU;
            if (rn < 31 && (thisMask & (1U << rn))) {
                int32_t simm9 = (int32_t)((ins >> 12) & 0x1ffU);
                if (simm9 & 0x100) simm9 -= 0x200;
                int64_t totalOff = (int64_t)regBaseOff[rn] + (int64_t)simm9;
                if (totalOff >= 0x10 && totalOff < 0x4000) {
                    FFAddUniqueU32Local(outOffs, &count, maxOut, (uint32_t)totalOff);
                }
            }
            continue;
        }
        // ldr/str wN, [xBase, #imm12*4] (callers with floatRegsOnly=NO validate TType == R4; invalidate rt afterwards)
        if ((ins & 0xffc00000U) == 0xb9400000U || (ins & 0xffc00000U) == 0xb9000000U) {
            uint32_t rt = ins & 0x1fU;
            uint32_t rn = (ins >> 5) & 0x1fU;
            if (!floatRegsOnly && rn < 31 && (thisMask & (1U << rn))) {
                uint32_t off = regBaseOff[rn] + ((ins >> 10) & 0xfffU) * 4U;
                if (off >= 0x10 && off < 0x4000) {
                    FFAddUniqueU32Local(outOffs, &count, maxOut, off);
                }
            }
            if ((ins & 0xffc00000U) == 0xb9400000U && rt < 31) {
                thisMask &= ~(1U << rt);
                regBaseOff[rt] = 0;
            }
            continue;
        }
        // Any general-purpose load clobbers rt (and rt2 for ldp)
        if ((ins & 0xffc00000U) == 0xf9400000U || (ins & 0xffc00000U) == 0xb9800000U ||
            (ins & 0xffc00000U) == 0x39400000U || (ins & 0xffc00000U) == 0x79400000U ||
            (ins & 0xffe00c00U) == 0xf8400000U || (ins & 0xffe00c00U) == 0xb8400000U) {
            uint32_t rt = ins & 0x1fU;
            if (rt < 31) {
                thisMask &= ~(1U << rt);
                regBaseOff[rt] = 0;
            }
            continue;
        }
        if ((ins & 0x7e400000U) == 0x28400000U) {
            uint32_t rt = ins & 0x1fU;
            uint32_t rt2 = (ins >> 10) & 0x1fU;
            if (rt < 31) { thisMask &= ~(1U << rt); regBaseOff[rt] = 0; }
            if (rt2 < 31) { thisMask &= ~(1U << rt2); regBaseOff[rt2] = 0; }
            continue;
        }
    }
    return count;
}

static int FFExtractMethodFloatOffsets(uint64_t fnAddr, uint32_t *outOffs, int maxOut) {
    return FFExtractMethodFloatOffsetsImpl(fnAddr, outOffs, maxOut, NO);
}

static int FFExtractMethodFloatOffsetsFollowTailMode(uint64_t fnAddr, uint32_t *outOffs, int maxOut, BOOL floatRegsOnly) {
    int n = FFExtractMethodFloatOffsetsImpl(fnAddr, outOffs, maxOut, floatRegsOnly);
    if (n > 0 || !fnAddr) return n;
    uint32_t insns[24] = {0};
    if (!FFProcMemRead(fnAddr, insns, sizeof(insns))) return 0;
    for (int i = 0; i < 24; ++i) {
        uint32_t ins = insns[i];
        // Follow unconditional branch `b tgt` (tail call past IFix stub or thunk)
        if ((ins & 0xfc000000U) == 0x14000000U) {
            int32_t imm26 = (int32_t)(ins & 0x03ffffffU);
            if (imm26 & 0x02000000) imm26 -= 0x04000000;
            if (imm26 > 24 || imm26 < 0) {
                uint64_t tgt = (uint64_t)((int64_t)(fnAddr + (uint64_t)i * 4ULL) + (int64_t)imm26 * 4LL);
                int n2 = FFExtractMethodFloatOffsetsImpl(tgt, outOffs, maxOut, floatRegsOnly);
                if (n2 > 0) return n2;
            }
        }
    }
    return 0;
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
        if (!FFProcMemRead(bjbcFn + off * 4ULL, insns + off, chunk * sizeof(uint32_t))) {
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

static uint32_t FFExtractFloatGetterFieldOffset(uint64_t fnAddr) {
    uint32_t offs[4] = {0};
    if (FFExtractMethodFloatOffsets(fnAddr, offs, 4) > 0) return offs[0];
    return 0;
}

/// Scans a Getter RVA for `ldr xN, [xThis, #imm]` or `ldrb wN, [xThis, #imm]` after any IFix prologue.
static uint32_t FFExtractGetterFieldOffset(uint64_t fnAddr, BOOL isByte, BOOL expectPointer) {
    if (!fnAddr) return 0;
    uint32_t insns[160] = {0};
    if (!FFProcMemRead(fnAddr, insns, 80 * sizeof(uint32_t))) return 0;
    (void)FFProcMemRead(fnAddr + 80 * sizeof(uint32_t), insns + 80, 80 * sizeof(uint32_t));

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
        if (!FFProcMemRead(sliceStart, buf + overlapInsns, toRead)) {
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
    uint64_t fieldOffsetsTable; // in UnityFramework
    uint64_t typesTable;        // in UnityFramework
    uint64_t assemblyCSharpMethodPtrs;
    uint32_t assemblyCSharpMethodCount;

    // Lazy 16KB VA-aligned metadata page caches (freed when FFResolveDynamicOffsets exits)
    uint64_t strStartVA;
    uint64_t strPageBase;
    size_t strHeadPad;
    uint32_t strPageCount;
    uint8_t *strCache;
    uint8_t *strPageState; // 0=unqueried, 1=loaded, 2=unmapped
    uint64_t tdStartVA;
    uint64_t tdPageBase;
    size_t tdHeadPad;
    uint32_t tdPageCount;
    uint8_t *tdCache;
    uint8_t *tdPageState;  // 0=unqueried, 1=loaded, 2=unmapped/partial
} FFIL2CPPContext;

static void FFFreeIL2CPPContext(FFIL2CPPContext *ctx) {
    if (!ctx) return;
    free(ctx->strCache);     ctx->strCache = NULL;
    free(ctx->strPageState); ctx->strPageState = NULL;
    free(ctx->tdCache);      ctx->tdCache = NULL;
    free(ctx->tdPageState);  ctx->tdPageState = NULL;
    ctx->strPageCount = 0;
    ctx->tdPageCount = 0;
}

static BOOL FFEnsureStrPage(FFIL2CPPContext *ctx, uint32_t pageIdx) {
    if (!ctx || !ctx->strCache || !ctx->strPageState || pageIdx >= ctx->strPageCount) return NO;
    uint8_t st = ctx->strPageState[pageIdx];
    if (st == 1) return YES;
    if (st == 2) return NO;
    uint64_t pageVA = ctx->strPageBase + (uint64_t)pageIdx * 0x4000ULL;
    uint64_t strEndVA = ctx->strStartVA + (uint64_t)ctx->strSz;
    uint64_t rStart = MAX(pageVA, ctx->strStartVA);
    uint64_t rEnd = MIN(pageVA + 0x4000ULL, strEndVA);
    if (rEnd <= rStart) {
        ctx->strPageState[pageIdx] = 2;
        return NO;
    }
    size_t toRead = (size_t)(rEnd - rStart);
    if (FFProcMemRead(rStart, ctx->strCache + (size_t)(rStart - ctx->strPageBase), toRead)) {
        ctx->strPageState[pageIdx] = 1;
        return YES;
    }
    ctx->strPageState[pageIdx] = 2;
    return NO;
}

static BOOL FFEnsureTdPage(FFIL2CPPContext *ctx, uint32_t pageIdx) {
    if (!ctx || !ctx->tdCache || !ctx->tdPageState || pageIdx >= ctx->tdPageCount) return NO;
    uint8_t st = ctx->tdPageState[pageIdx];
    if (st == 1) return YES;
    if (st == 2) return NO;
    uint64_t pageVA = ctx->tdPageBase + (uint64_t)pageIdx * 0x4000ULL;
    uint64_t tdEndVA = ctx->tdStartVA + (uint64_t)ctx->tdCount * (uint64_t)ctx->tdStride;
    uint64_t rStart = MAX(pageVA, ctx->tdStartVA);
    uint64_t rEnd = MIN(pageVA + 0x4000ULL, tdEndVA);
    if (rEnd <= rStart) {
        ctx->tdPageState[pageIdx] = 2;
        return NO;
    }
    size_t toRead = (size_t)(rEnd - rStart);
    if (FFProcMemRead(rStart, ctx->tdCache + (size_t)(rStart - ctx->tdPageBase), toRead)) {
        ctx->tdPageState[pageIdx] = 1;
        return YES;
    }
    ctx->tdPageState[pageIdx] = 2;
    return NO;
}

static BOOL FFReadTypeDef(const FFIL2CPPContext *cctx, uint32_t tid, uint32_t outU[24]) {
    if (!cctx || tid >= cctx->tdCount) return NO;
    FFIL2CPPContext *ctx = (FFIL2CPPContext *)cctx;
    uint64_t va = ctx->tdStartVA + (uint64_t)tid * (uint64_t)ctx->tdStride;
    if (ctx->tdCache && ctx->tdPageState && ctx->tdStartVA != 0) {
        uint32_t p0 = (uint32_t)((va - ctx->tdPageBase) >> 14);
        uint32_t p1 = (uint32_t)(((va + ctx->tdStride - 1ULL) - ctx->tdPageBase) >> 14);
        if (FFEnsureTdPage(ctx, p0) && (p1 == p0 || FFEnsureTdPage(ctx, p1))) {
            memcpy(outU, ctx->tdCache + ctx->tdHeadPad + (size_t)tid * (size_t)ctx->tdStride, ctx->tdStride);
            return YES;
        }
    }
    return FFProcMemRead(ctx->metaBase + ctx->tdOff + (uint64_t)tid * (uint64_t)ctx->tdStride, outU, ctx->tdStride);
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
        if (!FFProcMemRead(va, buf, len)) {
            if (!FFProcMemRead(va, buf, toPageEnd)) {
                buf[0] = '\0';
                return "";
            }
            len = toPageEnd;
        }
    } else if (!FFProcMemRead(va, buf, len)) {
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
    uint64_t cls = FFProcReadU64(ufBase + rva);
    if (cls < 0x100000000ULL || cls >= 0x0000800000000000ULL || (cls & 3ULL) != 0) {
        return YES;
    }
    uint64_t namePtr = FFProcReadU64(cls + nameOffset);
    if (namePtr < 0x100000000ULL || namePtr >= 0x0000800000000000ULL) return YES;
    char nm[64] = {0};
    if (!FFProcMemRead(namePtr, nm, sizeof(nm) - 1) || nm[0] == '\0') return YES;
    return expectedSubstr ? (strstr(nm, expectedSubstr) != NULL) : YES;
}

static BOOL FFInitIL2CPPContext(const FFTargetProcessInfo *pi,
                                const FFMachORanges *mr,
                                FFIL2CPPContext *ctx,
                                void (^logger)(NSString *)) {
    memset(ctx, 0, sizeof(*ctx));
    if (!pi->globalMetadataAddr) return NO;
    uint32_t hdr[66] = {0};
    if (!FFProcMemRead(pi->globalMetadataAddr, hdr, sizeof(hdr))) return NO;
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

    // Locate Assembly-CSharp.dll CodeGenModule in UnityFramework
    uint64_t acStr = FFFindCStringInRange(mr->cstringStart, mr->cstringEnd, "Assembly-CSharp.dll");
    if (acStr) {
        uint64_t cgm = FFFindU64InRange(mr->dataConstStart, mr->dataConstEnd, acStr, 8);
        if (!cgm && mr->dataStart) {
            cgm = FFFindU64InRange(mr->dataStart, mr->dataEnd, acStr, 8);
        }
        if (cgm) {
            uint32_t mcnt = FFProcReadU32(cgm + 8);
            uint64_t mptrs = FFProcReadU64(cgm + 16);
            if (mcnt > 1000 && mptrs >= mr->ufBase) {
                ctx->assemblyCSharpMethodCount = mcnt;
                ctx->assemblyCSharpMethodPtrs = mptrs;
            }
        }
    }

    // Locate MetadataRegistration -> fieldOffsets & types table by scanning 16KB page chunks in __DATA_CONST
    uint8_t *pageBuf = malloc(16384);
    if (pageBuf) {
        for (uint64_t cur = mr->dataConstStart; cur + 8 <= mr->dataConstEnd; ) {
            uint64_t nextPage = (cur & ~0x3fffULL) + 0x4000ULL;
            size_t toRead = (size_t)MIN(nextPage - cur, mr->dataConstEnd - cur);
            if (toRead >= 8 && FFProcMemRead(cur, pageBuf, toRead)) {
                for (size_t i = 0; i + 8 <= toRead; i += 8) {
                    uint64_t v = 0;
                    memcpy(&v, pageBuf + i, 8);
                    if (v == (uint64_t)ctx->tdCount) {
                        uint64_t pos = cur + i;
                        uint64_t foPtr = FFProcReadU64(pos + 8);
                        uint64_t typesPtr = FFProcReadU64(pos - 0x18);
                        if (foPtr >= mr->ufBase && foPtr < mr->dataEnd &&
                            typesPtr >= mr->ufBase && typesPtr < mr->dataEnd) {
                            ctx->fieldOffsetsTable = foPtr;
                            ctx->typesTable = typesPtr;
                            break;
                        }
                    }
                }
            }
            cur += (toRead > 0) ? toRead : 0x4000ULL;
            if (ctx->fieldOffsetsTable) break;
        }
        free(pageBuf);
    }

    FFLog(logger, @"IL2CPP: td=%u methods=%u acPtrs=%#llx fieldOffsets=%#llx",
          ctx->tdCount, ctx->mCount, ctx->assemblyCSharpMethodPtrs, ctx->fieldOffsetsTable);
    if (ctx->assemblyCSharpMethodPtrs == 0 || ctx->fieldOffsetsTable == 0) {
        return NO;
    }

    if (ctx->strSz > 0 && ctx->strSz <= 32U * 1024U * 1024U) {
        uint64_t strStart = ctx->metaBase + ctx->strOff;
        uint64_t strEnd = strStart + (uint64_t)ctx->strSz;
        uint64_t strBase = strStart & ~0x3fffULL;
        uint32_t sPages = (uint32_t)(((strEnd - strBase) + 0x3fffULL) >> 14);
        if (sPages > 0 && sPages <= 2560U) {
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
    if (tdBytes > 0 && tdBytes <= 32ULL * 1024ULL * 1024ULL) {
        uint64_t tdStart = ctx->metaBase + ctx->tdOff;
        uint64_t tdEnd = tdStart + tdBytes;
        uint64_t tdBase = tdStart & ~0x3fffULL;
        uint32_t tPages = (uint32_t)(((tdEnd - tdBase) + 0x3fffULL) >> 14);
        if (tPages > 0 && tPages <= 2560U) {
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
    return YES;
}

static uint32_t FFFindTypeDef(const FFIL2CPPContext *ctx, const char *targetNs, const char *targetName) {
    uint32_t count = ctx->tdCount;
    char nmBuf[160] = {0}, nsBuf[160] = {0};
    for (uint32_t idx = 0; idx < count; ++idx) {
        uint32_t u[24] = {0};
        if (!FFReadTypeDef(ctx, idx, u)) continue;
        const char *nm = FFMetaCStr(ctx, u[0], nmBuf, sizeof(nmBuf));
        if (strcmp(nm, targetName) == 0) {
            const char *ns = FFMetaCStr(ctx, u[1], nsBuf, sizeof(nsBuf));
            if (strcmp(ns, targetNs) == 0) {
                return idx;
            }
        }
    }
    return UINT32_MAX;
}

static uint32_t FFFindFieldOffsetInType(const FFIL2CPPContext *ctx,
                                        uint32_t tid,
                                        const char *fieldName,
                                        uint32_t *outTypeIdx) {
    if (tid >= ctx->tdCount) return UINT32_MAX;
    uint32_t u[24] = {0};
    if (!FFProcMemRead(ctx->metaBase + ctx->tdOff + (uint64_t)tid * ctx->tdStride, u, ctx->tdStride))
        return UINT32_MAX;
    uint32_t fStart = u[8];
    uint32_t fCnt = u[17] & 0xffffU;
    if (fStart == 0xffffffffU || fCnt == 0) return UINT32_MAX;
    uint64_t foArr = FFProcReadU64(ctx->fieldOffsetsTable + (uint64_t)tid * 8ULL);
    if (!foArr) return UINT32_MAX;

    for (uint32_t k = 0; k < fCnt; ++k) {
        uint32_t f[3] = {0};
        if (!FFProcMemRead(ctx->metaBase + ctx->fOff + (uint64_t)(fStart + k) * 12ULL, f, 12)) break;
        NSString *fn = FFMetaStr(ctx, f[0]);
        if (strcmp(fn.UTF8String ?: "", fieldName) == 0) {
            if (outTypeIdx) *outTypeIdx = f[1];
            return FFProcReadU32(foArr + (uint64_t)k * 4ULL);
        }
    }
    return UINT32_MAX;
}

static uint32_t FFResolveTypeDefIndexFromIl2CppType(const FFIL2CPPContext *ctx, uint32_t typeIdx);

static uint64_t FFFindACMethodAddr(const FFIL2CPPContext *ctx,
                                   uint64_t ufBase,
                                   uint32_t tid,
                                   const char *methodName,
                                   int expectedArgc) {
    if (!ctx || !ctx->assemblyCSharpMethodPtrs || !methodName) return 0;
    uint32_t curTid = tid;
    for (int depth = 0; depth < 6 && curTid < ctx->tdCount; ++depth) {
        uint32_t u[24] = {0};
        if (!FFProcMemRead(ctx->metaBase + ctx->tdOff + (uint64_t)curTid * ctx->tdStride, u, ctx->tdStride))
            return 0;
        uint32_t mStart = u[9];
        uint32_t mCnt = u[16] & 0xffffU;
        if (mStart != 0xffffffffU && mCnt > 0) {
            for (uint32_t k = 0; k < mCnt; ++k) {
                uint32_t m[10] = {0};
                if (!FFProcMemRead(ctx->metaBase + ctx->mOff + (uint64_t)(mStart + k) * ctx->mStride, m, ctx->mStride)) break;
                int pcnt = (int)((m[9] >> 16) & 0xffU);
                if (expectedArgc >= 0 && pcnt != expectedArgc) continue;
                NSString *mn = FFMetaStr(ctx, m[0]);
                if (strcmp(mn.UTF8String ?: "", methodName) == 0) {
                    uint32_t rid = m[7] & 0xffffffU;
                    if (rid >= 1 && rid <= ctx->assemblyCSharpMethodCount) {
                        uint64_t ptr = FFProcReadU64(ctx->assemblyCSharpMethodPtrs + (uint64_t)(rid - 1) * 8ULL);
                        if (ptr >= ufBase) return ptr;
                        if (ptr > 0 && ptr < 0x10000000ULL) return ufBase + ptr;
                    }
                }
            }
        }
        uint32_t nextTid = FFResolveTypeDefIndexFromIl2CppType(ctx, u[3]);
        if (nextTid == UINT32_MAX || nextTid == curTid) break;
        curTid = nextTid;
    }
    return 0;
}

static BOOL FFReadIl2CppTypeInfo(const FFIL2CPPContext *ctx,
                                   uint32_t typeIdx,
                                   uint32_t *outTType,
                                   uint32_t *outTypeDefIdx) {
    if (!ctx->typesTable) return NO;
    uint64_t tp = FFProcReadU64(ctx->typesTable + (uint64_t)typeIdx * 8ULL);
    if (!tp) return NO;
    uint64_t dv = FFProcReadU64(tp);
    uint32_t attrs = FFProcReadU32(tp + 8);
    uint32_t ttype = (attrs >> 16) & 0xffU;
    if (outTType) *outTType = ttype;
    if (outTypeDefIdx) {
        *outTypeDefIdx = ((ttype == 17 || ttype == 18) && dv < ctx->tdCount) ? (uint32_t)dv : UINT32_MAX;
    }
    return YES;
}

static uint32_t FFResolveTypeDefIndexFromIl2CppType(const FFIL2CPPContext *ctx, uint32_t typeIdx) {
    uint32_t tid = UINT32_MAX;
    FFReadIl2CppTypeInfo(ctx, typeIdx, NULL, &tid);
    return tid;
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
    for (int hop = 0; hop < 4 && curTid < ctx->tdCount; ++hop) {
        uint32_t u[24] = {0};
        if (!FFProcMemRead(ctx->metaBase + ctx->tdOff + (uint64_t)curTid * ctx->tdStride, u, ctx->tdStride)) break;
        uint32_t fStart = u[8];
        uint32_t fCnt = u[17] & 0xffffU;
        uint64_t foArr = FFProcReadU64(ctx->fieldOffsetsTable + (uint64_t)curTid * 8ULL);
        if (foArr && fStart != 0xffffffffU) {
            for (uint32_t k = 0; k < fCnt; ++k) {
                uint32_t f[3] = {0};
                if (!FFProcMemRead(ctx->metaBase + ctx->fOff + (uint64_t)(fStart + k) * 12ULL, f, 12)) break;
                uint32_t foff = FFProcReadU32(foArr + (uint64_t)k * 4ULL);
                if (foff < minOff || foff > maxOff) continue;
                uint32_t tt = 0, subTid = UINT32_MAX;
                if (FFReadIl2CppTypeInfo(ctx, f[1], &tt, &subTid) && subTid == targetTid) {
                    if (seen == occurrence) return foff;
                    seen++;
                }
            }
        }
        uint32_t parentTypeIdx = u[3];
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
    for (int hop = 0; hop < 3 && curTid < ctx->tdCount; ++hop) {
        uint32_t u[24] = {0};
        if (!FFProcMemRead(ctx->metaBase + ctx->tdOff + (uint64_t)curTid * ctx->tdStride, u, ctx->tdStride)) break;
        uint32_t fStart = u[8];
        uint32_t fCnt = u[17] & 0xffffU;
        uint64_t foArr = FFProcReadU64(ctx->fieldOffsetsTable + (uint64_t)curTid * 8ULL);
        if (foArr && fStart != 0xffffffffU) {
            for (uint32_t k = 0; k < fCnt; ++k) {
                uint32_t f[3] = {0};
                if (!FFProcMemRead(ctx->metaBase + ctx->fOff + (uint64_t)(fStart + k) * 12ULL, f, 12)) break;
                uint32_t foff = FFProcReadU32(foArr + (uint64_t)k * 4ULL);
                if (foff == targetOff) {
                    uint32_t tt = 0;
                    if (FFReadIl2CppTypeInfo(ctx, f[1], &tt, NULL) && tt == wantTType) return YES;
                }
            }
        }
        uint32_t parentTypeIdx = u[3];
        if (parentTypeIdx == 0xffffffffU) break;
        curTid = FFResolveTypeDefIndexFromIl2CppType(ctx, parentTypeIdx);
    }
    return NO;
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
    if (!ctx || tid >= ctx->tdCount || !outOffs || !ioCnt) return;
    uint32_t curTid = tid;
    for (int hop = 0; hop < 3 && curTid < ctx->tdCount; ++hop) {
        uint32_t u[24] = {0};
        if (!FFProcMemRead(ctx->metaBase + ctx->tdOff + (uint64_t)curTid * ctx->tdStride, u, ctx->tdStride)) break;
        uint32_t fStart = u[8], fCnt = u[17] & 0xffffU;
        uint64_t foArr = FFProcReadU64(ctx->fieldOffsetsTable + (uint64_t)curTid * 8ULL);
        if (foArr && fStart != 0xffffffffU) {
            for (uint32_t k = 0; k < fCnt; ++k) {
                uint32_t f[3] = {0};
                if (!FFProcMemRead(ctx->metaBase + ctx->fOff + (uint64_t)(fStart + k) * 12ULL, f, 12)) break;
                uint32_t foff = FFProcReadU32(foArr + (uint64_t)k * 4ULL);
                if (foff < 0x10 || foff >= 0x4000) continue;
                uint32_t tt = 0;
                if (!FFReadIl2CppTypeInfo(ctx, f[1], &tt, NULL) || tt != 0x0cU) continue; // IL2CPP_TYPE_R4 only!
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
                if (!ex) FFAddUniqueTuningOff(outOffs, ioCnt, foff);
            }
        }
        uint32_t mStart = u[9], mCnt = u[16] & 0xffffU;
        if (ctx->assemblyCSharpMethodPtrs && mStart != 0xffffffffU) {
            for (uint32_t k = 0; k < mCnt; ++k) {
                uint32_t m[10] = {0};
                if (!FFProcMemRead(ctx->metaBase + ctx->mOff + (uint64_t)(mStart + k) * ctx->mStride, m, ctx->mStride)) break;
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
                    uint64_t ptr = FFProcReadU64(ctx->assemblyCSharpMethodPtrs + (uint64_t)(rid - 1) * 8ULL);
                    if (ptr > 0 && ptr < 0x10000000ULL) ptr += ufBase;
                    if (ptr >= ufBase) {
                        uint32_t cands[8] = {0};
                        int nc = FFExtractMethodFloatOffsets(ptr, cands, 8);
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
        uint32_t parentTypeIdx = u[3];
        if (parentTypeIdx == 0xffffffffU) break;
        curTid = FFResolveTypeDefIndexFromIl2CppType(ctx, parentTypeIdx);
    }
}

/// Scans Match class for fields of type Player, List<Player>, or Dictionary<*, Player>
static void FFDiscoverMatchPlayerCollections(const FFIL2CPPContext *ctx,
                                             uint32_t matchTid,
                                             uint32_t playerTid,
                                             FFGameOffsets *outOffsets) {
    if (matchTid >= ctx->tdCount || playerTid >= ctx->tdCount || !ctx->typesTable) return;
    uint32_t u[24] = {0};
    if (!FFProcMemRead(ctx->metaBase + ctx->tdOff + (uint64_t)matchTid * ctx->tdStride, u, ctx->tdStride))
        return;
    uint32_t fStart = u[8];
    uint32_t fCnt = u[17] & 0xffffU;
    uint64_t foArr = FFProcReadU64(ctx->fieldOffsetsTable + (uint64_t)matchTid * 8ULL);
    if (!foArr || fStart == 0xffffffffU) return;

    uint32_t foundLocal = 0;
    uint32_t dictCount = 0;
    uint32_t listCount = 0;

    for (uint32_t k = 0; k < fCnt; ++k) {
        uint32_t f[3] = {0};
        if (!FFProcMemRead(ctx->metaBase + ctx->fOff + (uint64_t)(fStart + k) * 12ULL, f, 12)) break;
        uint32_t off = FFProcReadU32(foArr + (uint64_t)k * 4ULL);
        if (off < 0x10 || off > 0x2000) continue;

        uint64_t tp = FFProcReadU64(ctx->typesTable + (uint64_t)f[1] * 8ULL);
        if (!tp) continue;
        uint64_t dv = FFProcReadU64(tp);
        uint32_t attrs = FFProcReadU32(tp + 8);
        uint32_t ttype = (attrs >> 16) & 0xffU;

        if ((ttype == 17 || ttype == 18) && dv == playerTid && !foundLocal) {
            foundLocal = off;
        } else if (ttype == 21 && dv) {
            // GenericInst -> Il2CppGenericClass { type*, class_inst* }
            uint64_t baseTp = FFProcReadU64(dv);
            uint64_t classInst = FFProcReadU64(dv + 8);
            if (!baseTp || !classInst) continue;
            uint32_t baseTid = (uint32_t)FFProcReadU64(baseTp);
            uint32_t argc = FFProcReadU32(classInst);
            uint64_t argv = FFProcReadU64(classInst + 8);
            if (argc == 0 || argc > 4 || !argv) continue;

            // Check if last generic argument is COW.GamePlay.Player
            uint64_t argLastTp = FFProcReadU64(argv + (uint64_t)(argc - 1) * 8ULL);
            if (!argLastTp) continue;
            uint64_t argDv = FFProcReadU64(argLastTp);
            uint32_t argAttrs = FFProcReadU32(argLastTp + 8);
            uint32_t argTT = (argAttrs >> 16) & 0xffU;
            if ((argTT == 17 || argTT == 18) && argDv == playerTid) {
                uint32_t bu[24] = {0};
                if (baseTid < ctx->tdCount &&
                    FFProcMemRead(ctx->metaBase + ctx->tdOff + (uint64_t)baseTid * ctx->tdStride, bu, ctx->tdStride)) {
                    NSString *bname = FFMetaStr(ctx, bu[0]);
                    if ([bname hasPrefix:@"Dictionary`2"] && dictCount < FF_MAX_MATCH_PLAYER_DICTS) {
                        uint32_t stride = 0x18;
                        uint32_t valOff = 0x10;
                        if (argc >= 2) {
                            uint64_t keyTp = FFProcReadU64(argv);
                            uint32_t keyAttrs = keyTp ? FFProcReadU32(keyTp + 8) : 0;
                            uint32_t keyTT = (keyAttrs >> 16) & 0xffU;
                            uint64_t keyDv = keyTp ? FFProcReadU64(keyTp) : 0;
                            if (keyTT == 17 && keyDv < ctx->tdCount) {
                                uint32_t ku[24] = {0};
                                if (FFProcMemRead(ctx->metaBase + ctx->tdOff + keyDv * ctx->tdStride, ku, ctx->tdStride)) {
                                    uint32_t bitfield = ku[12];
                                    BOOL isEnum = (bitfield & 2U) != 0;
                                    if (!isEnum) {
                                        // Non-enum struct key (e.g. HMGPJFPFGNN = 24B -> Entry stride 40B, value +0x20)
                                        stride = 0x28;
                                        valOff = 0x20;
                                    }
                                }
                            }
                        }
                        outOffsets->matchPlayerDictOffsets[dictCount] = off;
                        outOffsets->matchPlayerDictEntryStrides[dictCount] = stride;
                        outOffsets->matchPlayerDictValueOffsets[dictCount] = valOff;
                        dictCount++;
                    } else if ([bname hasPrefix:@"List`1"] && listCount < FF_MAX_MATCH_PLAYER_LISTS) {
                        outOffsets->matchPlayerListOffsets[listCount++] = off;
                    }
                }
            }
        }
    }
    if (foundLocal) outOffsets->matchLocalPlayerOffset = foundLocal;
    if (dictCount) outOffsets->matchPlayerDictCount = dictCount;
    if (listCount) outOffsets->matchPlayerListCount = listCount;
}

#pragma mark - Disk Cache (per UnityFramework LC_UUID)

static NSString *FFCachePathForUUID(const uint8_t uuid[16]) {
    NSMutableString *hex = [NSMutableString stringWithCapacity:32];
    for (int i = 0; i < 16; ++i) [hex appendFormat:@"%02x", uuid[i]];
    NSString *docs = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    return [docs stringByAppendingPathComponent:[NSString stringWithFormat:@"ff_offsets_v16_%@.plist", hex]];
}

static BOOL FFLoadCachedOffsets(const uint8_t uuid[16], FFGameOffsets *outOffsets) {
    NSData *d = [NSData dataWithContentsOfFile:FFCachePathForUUID(uuid)];
    if (d.length != sizeof(FFGameOffsets)) return NO;
    FFGameOffsets tmp = {0};
    [d getBytes:&tmp length:sizeof(tmp)];
    tmp.resolvedSourceSummary = nil;
    if (!tmp.valid || !tmp.completeDynamic ||
        !tmp.cameraManagerRVA || !tmp.gameFacadeTypeInfoRVA ||
        !tmp.matchGameTypeInfoRVA || !tmp.baseGameTypeInfoRVA || !tmp.playerTypeInfoRVA ||
        tmp.matchGameTypeInfoRVA == tmp.gameFacadeTypeInfoRVA ||
        !tmp.playerTeamByteOffset || !tmp.gblbSightFlagOffset || !tmp.weaponStateMgrOffset ||
        !tmp.playerBoneResolverOffset || !tmp.boneResolverDictOffset ||
        !tmp.entityCachedTransformDictOffset ||
        !tmp.playerLastAimInfoOffset || !tmp.playerAuxAimInfoOffset ||
        !tmp.playerLastAimTargetOffset || !tmp.playerEAimAssistOffset ||
        !tmp.aimInfoColliderOffset || !tmp.aimInfoPointOffset ||
        !tmp.aimInfoStartPosOffset || !tmp.aimInfoTraceVecOffset ||
        !tmp.springRotActiveOffset || !tmp.shakeCtrlActiveOffset ||
        !tmp.weaponStateObjOffset || !tmp.weaponStateIsFiringOffset) return NO;
    tmp.resolvedSourceSummary = @"Động (Cache)";
    *outOffsets = tmp;
    return YES;
}

static void FFSaveCachedOffsets(const uint8_t uuid[16], const FFGameOffsets *o) {
    FFGameOffsets copy = *o;
    copy.resolvedSourceSummary = nil;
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

    if (procInfo->hasUUID && FFLoadCachedOffsets(procInfo->unityFrameworkUUID, outOffsets)) {
        FFLog(logger, @"Offset Cache HIT (UUID matched%@) -> sẵn sàng tức thì",
              outOffsets->hasFullCombatTunings ? @" + Tunings" : @"");
        return YES;
    }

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
        if (FFProcMemRead(camGetMainFn, insns, sizeof(insns))) {
            uint64_t hop1 = 0;
            for (int i = 0; i < 8; ++i) {
                if (FFDecodeBL(camGetMainFn + i * 4ULL, insns[i], &hop1)) {
                    uint32_t h1Insns[12] = {0};
                    if (FFProcMemRead(hop1, h1Insns, sizeof(h1Insns))) {
                        uint64_t mgrGlobal = 0;
                        if (FFDecodeADRPLdr(hop1, h1Insns[0], h1Insns[1], &mgrGlobal, NULL) && mgrGlobal > mr.ufBase) {
                            outOffsets->cameraManagerRVA = mgrGlobal - mr.ufBase;
                            FFLog(logger, @"Dynamic CameraManager RVA = %#llx", outOffsets->cameraManagerRVA);
                        } else {
                            for (int j = 0; j < 8; ++j) {
                                uint64_t getCamMgrFn = 0;
                                if (FFDecodeBL(hop1 + j * 4ULL, h1Insns[j], &getCamMgrFn)) {
                                    uint32_t mgrInsns[4] = {0};
                                    if (FFProcMemRead(getCamMgrFn, mgrInsns, sizeof(mgrInsns)) &&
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
        if (FFProcMemRead(camCountFn, insns, sizeof(insns))) {
            for (int i = 0; i < 8; ++i) {
                uint64_t inner = 0;
                if (FFDecodeBL(camCountFn + i * 4ULL, insns[i], &inner)) {
                    uint32_t mInsns[8] = {0};
                    uint64_t vecGlobal = 0;
                    if (FFProcMemRead(inner, mInsns, sizeof(mInsns)) &&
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
        if (FFProcMemRead(camCurFn, insns, sizeof(insns))) {
            for (int i = 4; i < 20; ++i) {
                uint64_t lookupFn = 0;
                if (!FFDecodeBL(camCurFn + i * 4ULL, insns[i], &lookupFn)) continue;
                uint32_t lInsns[48] = {0};
                if (!FFProcMemRead(lookupFn, lInsns, sizeof(lInsns))) continue;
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
        if (FFProcMemRead(camSetFovFn, insns, sizeof(insns))) {
            for (int i = 10; i < 46; ++i) {
                uint64_t setFovImpl = 0;
                if (FFDecodeBL(camSetFovFn + i * 4ULL, insns[i], &setFovImpl)) {
                    uint32_t fInsns[64] = {0};
                    BOOL gotFov = NO;
                    if (FFProcMemRead(setFovImpl, fInsns, sizeof(fInsns))) {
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
        if (FFProcMemRead(tfGetPosFn, insns, sizeof(insns))) {
            for (int i = 20; i < 35; ++i) {
                uint64_t getPosImpl = 0;
                if (FFDecodeBL(tfGetPosFn + i * 4ULL, insns[i], &getPosImpl)) {
                    uint32_t gInsns[12] = {0};
                    if (FFProcMemRead(getPosImpl, gInsns, sizeof(gInsns))) {
                        uint64_t getAccessFn = 0;
                        if (FFDecodeBL(getPosImpl + 16, gInsns[4], &getAccessFn)) {
                            uint32_t aInsns[20] = {0};
                            if (FFProcMemRead(getAccessFn, aInsns, sizeof(aInsns))) {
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

        if (facadeTid != UINT32_MAX) {
            uint32_t fOff = FFFindFieldOffsetInType(&ctx, facadeTid, "CurrentMatchGame", NULL);
            if (fOff != UINT32_MAX) outOffsets->gameFacadeCurrentMatchGameOffset = fOff;

            // Find GameFacade_TypeInfo & MatchGame_TypeInfo slots in __bss from GameFacade::CurrentMatch
            // Continuously track register values across the entire body (never stop early on GameFacade match!)
            // and require `ldrb w*, [xCls, #0x130]`'s base register itself to trace directly back to the slot.
            uint64_t curMatchAddr = FFFindACMethodAddr(&ctx, mr.ufBase, facadeTid, "CurrentMatch", 0);
            if (curMatchAddr) {
                uint32_t insns[96] = {0};
                if (FFProcMemRead(curMatchAddr, insns, sizeof(insns))) {
                    uint64_t regSlot[32] = {0};
                    uint64_t regLoadedClassSlot[32] = {0};
                    uint64_t resolvedFacadeRVA = 0;
                    uint64_t resolvedMatchGameRVA = 0;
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
                if (FFProcMemRead(getEntAddr, insns, sizeof(insns))) {
                    for (int i = 0; i + 2 < 32; ++i) {
                        uint64_t tiSlot = 0;
                        if (FFDecodeADRPAdd(getEntAddr + i * 4ULL, insns[i], insns[i + 1], &tiSlot, NULL) &&
                            tiSlot >= mr.dataStart) {
                            uint64_t candRVA = tiSlot - mr.ufBase;
                            if (FFVerifyInitializedTypeInfoName(mr.ufBase, candRVA,
                                                                outOffsets->il2cppClassNameOffset,
                                                                "BaseGame")) {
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
                if (insns && FFProcMemRead(playerProbeFn, insns, 256 * sizeof(uint32_t))) {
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

            if (matchTypeIdx != UINT32_MAX && playerTid != UINT32_MAX) {
                uint32_t matchTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, matchTypeIdx);
                if (matchTid != UINT32_MAX) {
                    FFDiscoverMatchPlayerCollections(&ctx, matchTid, playerTid, outOffsets);
                    FFLog(logger, @"Dynamic Match[%u]: dicts=%u lists=%u local=%#x",
                          matchTid, outOffsets->matchPlayerDictCount,
                          outOffsets->matchPlayerListCount, outOffsets->matchLocalPlayerOffset);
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
                if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)playerTid * ctx.tdStride, pu, ctx.tdStride)) {
                    uint32_t fStart = pu[8], fCnt = pu[17] & 0xffffU;
                    uint64_t foArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)playerTid * 8ULL);
                    if (foArr && fStart != 0xffffffffU) {
                        for (uint32_t k = 0; k < fCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(fStart + k) * 12ULL, f, 12)) break;
                            uint32_t foff = FFProcReadU32(foArr + (uint64_t)k * 4ULL);
                            if (foff <= fCadet || foff > fCadet + 0x20U) continue;
                            uint32_t tt = 0, subTid = UINT32_MAX;
                            if (FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid) && tt == 17 && subTid != UINT32_MAX) {
                                uint32_t su[24] = {0};
                                if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)subTid * ctx.tdStride, su, ctx.tdStride)) {
                                    uint32_t sfStart = su[8], sfCnt = su[17] & 0xffffU;
                                    uint64_t sfoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)subTid * 8ULL);
                                    if (sfoArr && sfStart != 0xffffffffU) {
                                        for (uint32_t sk = 0; sk < sfCnt; ++sk) {
                                            uint32_t sf[3] = {0};
                                            if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(sfStart + sk) * 12ULL, sf, 12)) break;
                                            uint32_t stt = 0;
                                            uint32_t sfo = FFProcReadU32(sfoArr + (uint64_t)sk * 4ULL);
                                            if (FFReadIl2CppTypeInfo(&ctx, sf[1], &stt, NULL) && stt == 5 && sfo >= 0x10U) {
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
                uint32_t insns[48] = {0};
                if (FFProcMemRead(itemFn, insns, sizeof(insns))) {
                    uint64_t innerItemFn = 0;
                    for (int i = 14; i < 48; ++i) {
                        uint64_t tgt = 0;
                        if ((insns[i] & 0xfc000000U) == 0x14000000U &&
                            FFDecodeBL(itemFn + (uint64_t)i * 4ULL, insns[i], &tgt)) {
                            innerItemFn = tgt;
                            break;
                        }
                    }
                    if (innerItemFn) {
                        uint32_t iIns[64] = {0};
                        if (FFProcMemRead(innerItemFn, iIns, sizeof(iIns))) {
                            uint32_t mainOff = 0, altOff = 0;
                            for (int i = 14; i < 63; ++i) {
                                uint32_t w = iIns[i];
                                if ((w & 0xffc003e0U) == 0x39400260U) {
                                    uint32_t bOff = (w >> 10) & 0xfffU;
                                    if (bOff >= 0x80 && bOff < 0x400) outOffsets->itemMgrUseAltFlagOffset = bOff;
                                }
                                if ((w & 0xffc003ffU) == 0xf9400260U && i + 1 < 64 &&
                                    (iIns[i + 1] == 0xd65f03c0U || (i + 4 < 64 && iIns[i + 4] == 0xd65f03c0U))) {
                                    uint32_t pOff = ((w >> 10) & 0xfffU) * 8U;
                                    if (pOff >= 0x40 && pOff < 0x200) {
                                        if (!mainOff) mainOff = pOff;
                                        else if (!altOff && pOff != mainOff) altOff = pOff;
                                    }
                                }
                            }
                            if (mainOff) outOffsets->itemMgrMainItemOffset = mainOff;
                            if (altOff) outOffsets->itemMgrAltItemOffset = altOff;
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
                if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)playerTid * ctx.tdStride, pu, ctx.tdStride)) {
                    uint32_t fStart = pu[8], fCnt = pu[17] & 0xffffU;
                    uint64_t foArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)playerTid * 8ULL);
                    if (foArr && fStart != 0xffffffffU) {
                        for (uint32_t k = 0; k < fCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(fStart + k) * 12ULL, f, 12)) break;
                            if (FFProcReadU32(foArr + (uint64_t)k * 4ULL) == sightRotOff) {
                                uint32_t gblbTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, f[1]);
                                if (gblbTid != UINT32_MAX) {
                                    uint32_t gu[24] = {0};
                                    if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)gblbTid * ctx.tdStride, gu, ctx.tdStride)) {
                                        uint32_t gfStart = gu[8], gfCnt = gu[17] & 0xffffU;
                                        uint64_t gfoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)gblbTid * 8ULL);
                                        uint32_t boolOffs[4] = {0}, boolCnt = 0;
                                        uint32_t floatOffs[6] = {0}, floatCnt = 0;
                                        uint32_t vecOff = 0;
                                        if (gfoArr && gfStart != 0xffffffffU) {
                                            for (uint32_t gk = 0; gk < gfCnt; ++gk) {
                                                uint32_t gf[3] = {0};
                                                if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(gfStart + gk) * 12ULL, gf, 12)) break;
                                                uint32_t gfo = FFProcReadU32(gfoArr + (uint64_t)gk * 4ULL);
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
                uint32_t weaponTid = FFResolveTypeDefIndexFromIl2CppType(&ctx, weaponTypeIdx);
                if (weaponTid != UINT32_MAX) {
                    uint32_t wu[24] = {0};
                    if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)weaponTid * ctx.tdStride, wu, ctx.tdStride)) {
                        uint32_t wfStart = wu[8], wfCnt = wu[17] & 0xffffU;
                        uint64_t wfoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)weaponTid * 8ULL);
                        if (wfoArr && wfStart != 0xffffffffU) {
                            uint32_t fOffs[512] = {0};
                            uint32_t fTypes[512] = {0};
                            uint32_t fTT[512] = {0};
                            uint32_t nF = MIN(wfCnt, (uint32_t)512);
                            for (uint32_t wk = 0; wk < nF; ++wk) {
                                uint32_t wf[3] = {0};
                                if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(wfStart + wk) * 12ULL, wf, 12)) {
                                    nF = wk;
                                    break;
                                }
                                fOffs[wk] = FFProcReadU32(wfoArr + (uint64_t)wk * 4ULL);
                                fTypes[wk] = wf[1];
                                uint32_t wtt = 0, wSubTid = UINT32_MAX;
                                FFReadIl2CppTypeInfo(&ctx, wf[1], &wtt, &wSubTid);
                                fTT[wk] = wtt;

                                // Identify weapon action-state controller (`BOCJHNFAEKF`) via back-ptr to weaponTid + bool at +0x20
                                if (wSubTid != UINT32_MAX && fOffs[wk] >= 0x40 && fOffs[wk] <= 0x120) {
                                    uint32_t su[24] = {0};
                                    if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)wSubTid * ctx.tdStride, su, ctx.tdStride)) {
                                        uint32_t sfStart = su[8], sfCnt = su[17] & 0xffffU;
                                        uint64_t sfoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)wSubTid * 8ULL);
                                        if (sfoArr && sfStart != 0xffffffffU && sfCnt >= 4 && sfCnt <= 10) {
                                            uint32_t boolOff = 0;
                                            BOOL hasSelfBackPtr = NO;
                                            for (uint32_t sk = 0; sk < sfCnt; ++sk) {
                                                uint32_t sf[3] = {0};
                                                if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(sfStart + sk) * 12ULL, sf, 12)) break;
                                                uint32_t sfo = FFProcReadU32(sfoArr + (uint64_t)sk * 4ULL);
                                                uint32_t stt = 0, backTid = UINT32_MAX;
                                                if (FFReadIl2CppTypeInfo(&ctx, sf[1], &stt, &backTid)) {
                                                    if (stt == 2 && sfo >= 0x18 && sfo <= 0x30) boolOff = sfo;
                                                    if (backTid == weaponTid && sfo >= 0x20) hasSelfBackPtr = YES;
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
                            // Match sighting bool cluster near tail (`bool[0], bool[1], ..., bool[k], bool[k+1], uint32` at +4)
                            for (uint32_t wk = 2; wk + 2 < nF; ++wk) {
                                if (fOffs[wk] >= 0x600 && fOffs[wk] < 0x900 &&
                                    fTT[wk - 2] == 2 && fTT[wk - 1] == 2 &&
                                    fOffs[wk - 1] == fOffs[wk - 2] + 1U &&
                                    fTT[wk] == 2 && fTT[wk + 1] == 2 && fTT[wk + 2] == 9 &&
                                    fOffs[wk + 1] == fOffs[wk] + 1U && fOffs[wk + 2] == fOffs[wk] + 4U) {
                                    outOffsets->weaponIsSightingOffset = fOffs[wk];
                                    break;
                                }
                            }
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
            if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)camBaseTid * ctx.tdStride, camBaseU, ctx.tdStride)) {
                uint32_t cbfStart = camBaseU[8], cbfCnt = camBaseU[17] & 0xffffU;
                uint64_t cbfoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)camBaseTid * 8ULL);
                if (cbfoArr && cbfStart != 0xffffffffU) {
                    uint32_t nnbTid = FFFindTypeDef(&ctx, "COW.GamePlay", "NNBIBGIFEJP");
                    uint32_t ojoTid = FFFindTypeDef(&ctx, "COW.GamePlay", "OJONAJONOAI");
                    for (uint32_t k = 0; k < cbfCnt; ++k) {
                        uint32_t f[3] = {0};
                        if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(cbfStart + k) * 12ULL, f, 12)) break;
                        uint32_t foff = FFProcReadU32(cbfoArr + (uint64_t)k * 4ULL);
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
                if (ins && FFProcMemRead(setVisFn, ins, 320 * sizeof(uint32_t))) {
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
                if (FFProcMemRead(renVisFn, ins, sizeof(ins))) {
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
                if (FFProcMemRead(curCtrlFn, cIns, sizeof(cIns))) {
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
            uint64_t dbgFi1Fn = 0, dbgFi2Fn = 0, dbgScFn = 0;
            BOOL dbgFi1Read = NO, dbgScRead = NO;
            uint32_t dbgFi1Ins0 = 0, dbgScIns0 = 0;
            if (attrTid != UINT32_MAX) {
                uint32_t tmp[8] = {0};
                dbgFi1Fn = FFFindACMethodAddr(&ctx, mr.ufBase, attrTid, "get_FireIntervalScale", 0);
                outOffsets->fnAttrFireInterval1 = dbgFi1Fn;
                dbgFi1Read = dbgFi1Fn ? FFProcMemRead(dbgFi1Fn, &dbgFi1Ins0, sizeof(dbgFi1Ins0)) : NO;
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
                dbgScRead = dbgScFn ? FFProcMemRead(dbgScFn, &dbgScIns0, sizeof(dbgScIns0)) : NO;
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

            uint32_t weaponTid = FFFindTypeDef(&ctx, "COW.GamePlay", "LLKBKJNHFAO");
            uint32_t gunFeelTid = FFFindTypeDef(&ctx, "COW", "WeaponGunFeelProfileData");
            uint32_t hfcaTid = FFFindTypeDef(&ctx, "COW.GamePlay", "HFCAFDGAPDF");
            uint32_t mmekTid = FFFindTypeDef(&ctx, "COW.GamePlay", "MMEKAHLMNPB");
            uint32_t wpnStateTid = FFFindTypeDef(&ctx, "COW.GamePlay", "BOCJHNFAEKF");
            uint32_t jkcdTid = FFFindTypeDef(&ctx, "COW.GamePlay", "JKCDOBEMEAN");
            uint32_t cadeTid = FFFindTypeDef(&ctx, "COW.GamePlay", "CADEFBGCPFE");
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
                        if (FFProcMemRead(kpcFn, kpcInsns, sizeof(kpcInsns))) {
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
                if (jkcdTid != UINT32_MAX && cadeTid != UINT32_MAX) {
                    uint32_t fSub = FFFindFieldOffsetByType(&ctx, jkcdTid, cadeTid, 0x400, 0x1000, 0);
                    if (fSub != UINT32_MAX) outOffsets->weaponSubStatOffset = fSub;
                }
                static const char *const kWpnFiNeedles[] = {"fireinterval", "firerate", "shootinterval", "shootspeed"};
                static const char *const kWpnScNeedles[] = {"scatter", "spread", "accuracy", "bloom"};
                static const char *const kWpnRcNeedles[] = {"recoil", "kick", "cam"};
                static const char *const kWpnExNeedles[] = {"recover", "reset", "threshold", "cool", "time", "duration"};
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, weaponTid, kWpnFiNeedles, 4, kWpnExNeedles, 6,
                                                 outOffsets->weaponFireIntervalOffsets, &outOffsets->weaponFireIntervalCount);
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, weaponTid, kWpnScNeedles, 4, kWpnExNeedles, 6,
                                                 outOffsets->weaponScatterOffsets, &outOffsets->weaponScatterCount);
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, weaponTid, kWpnRcNeedles, 3, kWpnExNeedles, 6,
                                                 outOffsets->weaponRecoilOffsets, &outOffsets->weaponRecoilCount);

                // Obfuscated LLKBKJNHFAO float getters: LFPFBFJBDIP (fire interval), GMPHCAKHNFK, KGLCPMPEILO (scatter), LCIEDDAOEIC (GunFeel)
                uint32_t wtmp[8] = {0};
                outOffsets->fnWpnFireInterval1 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "LFPFBFJBDIP", 0);
                outOffsets->fnWpnFireInterval2 = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "GMPHCAKHNFK", 0);
                outOffsets->fnWpnScatter = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "KGLCPMPEILO", 0);
                outOffsets->fnWpnGunFeelGetter = FFFindACMethodAddr(&ctx, mr.ufBase, weaponTid, "LCIEDDAOEIC", 0);
                if (outOffsets->fnWpnGunFeelGetter) {
                    uint32_t gfOff = FFExtractGetterFieldOffset(outOffsets->fnWpnGunFeelGetter, NO, YES);
                    if (gfOff >= 0x100 && gfOff < 0x1000) outOffsets->weaponGunFeelOffset = gfOff;
                }
                const uint64_t wpnFiFns[2] = {outOffsets->fnWpnFireInterval1, outOffsets->fnWpnFireInterval2};
                for (int m = 0; m < 2; ++m) {
                    int nw = FFExtractMethodFloatOffsetsFollowTail(wpnFiFns[m], wtmp, 8);
                    for (int i = 0; i < nw; ++i) {
                        if (FFIsTypeFieldWithTType(&ctx, weaponTid, wtmp[i], 0x0cU)) {
                            FFAddUniqueTuningOff(outOffsets->weaponFireIntervalOffsets, &outOffsets->weaponFireIntervalCount, wtmp[i]);
                        }
                    }
                }
                int nwSc = FFExtractMethodFloatOffsetsFollowTail(outOffsets->fnWpnScatter, wtmp, 8);
                for (int i = 0; i < nwSc; ++i) {
                    if (FFIsTypeFieldWithTType(&ctx, weaponTid, wtmp[i], 0x0cU)) {
                        FFAddUniqueTuningOff(outOffsets->weaponScatterOffsets, &outOffsets->weaponScatterCount, wtmp[i]);
                    }
                }
            }
            if (gunFeelTid != UINT32_MAX) {
                static const char *const kGfRcNeedles[] = {"recoil", "kick", "shake", "climb", "pitch", "yaw", "spring", "punch", "cam"};
                static const char *const kGfScNeedles[] = {"scatter", "spread", "accuracy", "bloom", "deviation"};
                static const char *const kGfExNeedles[] = {"recover", "reset", "speed", "time", "duration", "damp", "cool", "limit", "threshold"};
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, gunFeelTid, kGfRcNeedles, 9, kGfExNeedles, 9,
                                                 outOffsets->gunFeelRecoilOffsets, &outOffsets->gunFeelRecoilCount);
                FFScanMatchingR4MethodsAndFields(&ctx, mr.ufBase, gunFeelTid, kGfScNeedles, 5, kGfExNeedles, 9,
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
            FFLog(logger, @"Dynamic Tunings: fi1=%#x fi2=%#x sc=%#x attr(%u/%u/%u)[%#x,%#x] wpn(%u/%u/%u) gf(%u/%u)[%#x] rT=%#x/%#x st=%#x+%#x fcam=%#x eAim=%#x",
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
                  outOffsets->playerEAimAssistOffset);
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
                uint32_t aimInfoTypeIdx = UINT32_MAX;
                uint32_t pu[24] = {0};
                if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)playerTid * ctx.tdStride, pu, ctx.tdStride)) {
                    uint32_t pfStart = pu[8];
                    uint32_t pfCnt = pu[17] & 0xffffU;
                    uint64_t pfoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)playerTid * 8ULL);
                    if (pfoArr && pfStart != 0xffffffffU) {
                        uint32_t bestTargetOff = UINT32_MAX;
                        for (uint32_t k = 0; k < pfCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(pfStart + k) * 12ULL, f, 12)) break;
                            uint32_t foff = FFProcReadU32(pfoArr + (uint64_t)k * 4ULL);
                            if (foff == outOffsets->playerLastAimInfoOffset) {
                                aimInfoTypeIdx = f[1];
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
                                if (FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid) && tt == 18 && foff < bestTargetOff) {
                                    bestTargetOff = foff;
                                }
                            }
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
                        if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)hitInfoTid * ctx.tdStride, hu, ctx.tdStride)) {
                            uint32_t hfStart = hu[8], hfCnt = hu[17] & 0xffffU;
                            uint64_t hfoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)hitInfoTid * 8ULL);
                            uint32_t vecCount = 0;
                            BOOL gotHitPart = NO, gotDist = NO;
                            if (hfoArr && hfStart != 0xffffffffU) {
                                for (uint32_t k = 0; k < hfCnt; ++k) {
                                    uint32_t f[3] = {0};
                                    if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(hfStart + k) * 12ULL, f, 12)) break;
                                    uint32_t foff = FFProcReadU32(hfoArr + (uint64_t)k * 4ULL);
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
                                    if (!FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)subTid * ctx.tdStride, su, ctx.tdStride)) continue;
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
                if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)playerTid * ctx.tdStride, pu, ctx.tdStride)) {
                    uint32_t pfStart = pu[8];
                    uint32_t pfCnt = pu[17] & 0xffffU;
                    uint64_t pfoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)playerTid * 8ULL);
                    if (pfoArr && pfStart != 0xffffffffU) {
                        for (uint32_t k = 0; k < pfCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(pfStart + k) * 12ULL, f, 12)) break;
                            uint32_t foff = FFProcReadU32(pfoArr + (uint64_t)k * 4ULL);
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
                if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)boneResTid * ctx.tdStride, bu, ctx.tdStride)) {
                    uint32_t bfStart = bu[8];
                    uint32_t bfCnt = bu[17] & 0xffffU;
                    uint64_t bfoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)boneResTid * 8ULL);
                    if (bfoArr && bfStart != 0xffffffffU) {
                        for (uint32_t k = 0; k < bfCnt; ++k) {
                            uint32_t f[3] = {0};
                            if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(bfStart + k) * 12ULL, f, 12)) break;
                            uint32_t foff = FFProcReadU32(bfoArr + (uint64_t)k * 4ULL);
                            if (foff < 0x10 || foff > 0x60) continue;
                            uint64_t tp = ctx.typesTable ? FFProcReadU64(ctx.typesTable + (uint64_t)f[1] * 8ULL) : 0;
                            if (!tp) continue;
                            uint64_t dv = FFProcReadU64(tp);
                            uint32_t attrs = FFProcReadU32(tp + 8);
                            uint32_t tt = (attrs >> 16) & 0xffU;
                            if (tt == 21 && dv) {
                                uint64_t baseTp = FFProcReadU64(dv);
                                uint32_t baseTid = baseTp ? (uint32_t)FFProcReadU64(baseTp) : UINT32_MAX;
                                uint32_t dtu[24] = {0};
                                if (baseTid < ctx.tdCount &&
                                    FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)baseTid * ctx.tdStride, dtu, ctx.tdStride)) {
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
            if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)lvlIceWallTid * ctx.tdStride, iu, ctx.tdStride)) {
                uint32_t ifStart = iu[8], ifCnt = iu[17] & 0xffffU;
                uint64_t ifoArr = FFProcReadU64(ctx.fieldOffsetsTable + (uint64_t)lvlIceWallTid * 8ULL);
                uint32_t vecTypeIdx = UINT32_MAX, quatTypeIdx = UINT32_MAX;
                if (ifoArr && ifStart != 0xffffffffU) {
                    for (uint32_t k = 0; k < ifCnt; ++k) {
                        uint32_t f[3] = {0};
                        if (!FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(ifStart + k) * 12ULL, f, 12)) break;
                        uint32_t foff = FFProcReadU32(ifoArr + (uint64_t)k * 4ULL);
                        uint32_t tt = 0, subTid = UINT32_MAX;
                        if (!FFReadIl2CppTypeInfo(&ctx, f[1], &tt, &subTid)) continue;
                        if (playerTid != UINT32_MAX && subTid == playerTid && foff >= 0x180 && foff <= 0x200) {
                            outOffsets->levelIceWallOwnerOffset = foff;
                        }
                        if (tt == 17 && subTid != UINT32_MAX && foff >= 0x1d0 && foff <= 0x220) {
                            uint32_t subFields = 0;
                            uint32_t su[24] = {0};
                            if (FFProcMemRead(ctx.metaBase + ctx.tdOff + (uint64_t)subTid * ctx.tdStride, su, ctx.tdStride)) {
                                subFields = su[17] & 0xffffU;
                                // UnityEngine.Vector3 has >= 3 fields (x,y,z), Quaternion has 4 (x,y,z,w) -> match pos before rot (+12B apart)
                                if (k + 1 < ifCnt) {
                                    uint32_t nf[3] = {0};
                                    if (FFProcMemRead(ctx.metaBase + ctx.fOff + (uint64_t)(ifStart + k + 1) * 12ULL, nf, 12)) {
                                        uint32_t nfo = FFProcReadU32(ifoArr + (uint64_t)(k + 1) * 4ULL);
                                        uint32_t ntt = 0, nSubTid = UINT32_MAX;
                                        if (FFReadIl2CppTypeInfo(&ctx, nf[1], &ntt, &nSubTid) && ntt == 17 && nfo == foff + 12U) {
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

        BOOL complete = (facadeTid != UINT32_MAX &&
                         matchGameTid != UINT32_MAX &&
                         baseGameTid != UINT32_MAX &&
                         playerTid != UINT32_MAX);
        BOOL hasAttrs = (outOffsets->attrFireIntervalCount > 0 ||
                         outOffsets->attrScatterCount > 0);
        BOOL hasWpn = (outOffsets->weaponFireIntervalCount > 0 ||
                       outOffsets->weaponScatterCount > 0);
        outOffsets->completeDynamic = complete;
        outOffsets->hasFullCombatTunings = (complete && hasAttrs && hasWpn);
        outOffsets->resolvedSourceSummary = outOffsets->hasFullCombatTunings
            ? @"Động (Full)"
            : (complete ? @"Động" : @"Động (cơ bản)");
        if (complete && procInfo->hasUUID) {
            FFSaveCachedOffsets(procInfo->unityFrameworkUUID, outOffsets);
        } else if (!complete) {
            FFLog(logger, @"Partial metadata (gf=%u mg=%u bg=%u pl=%u) -> dùng baseline kết hợp, chưa lưu cache",
                  facadeTid, matchGameTid, baseGameTid, playerTid);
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

BOOL FFProbeResidentCombatMethods(const FFTargetProcessInfo *procInfo,
                                  FFGameOffsets *ioOffsets,
                                  void (^logger)(NSString *line)) {
    if (!procInfo || !ioOffsets || !ioOffsets->valid) return NO;

    uint32_t prevAttrs = ioOffsets->attrFireIntervalCount + ioOffsets->attrScatterCount;
    uint32_t prevWpn = ioOffsets->weaponFireIntervalCount + ioOffsets->weaponScatterCount;
    uint32_t prevGfOff = ioOffsets->weaponGunFeelOffset;

    uint32_t tmp[8] = {0};
    if (ioOffsets->attrFireIntervalCount == 0 || !ioOffsets->attrFireIntervalScaleOffset || !ioOffsets->attrFireIntervalScaleTwoOffset) {
        if (ioOffsets->fnAttrFireInterval1) {
            int n = FFExtractMethodFloatOffsetsFollowTailMode(ioOffsets->fnAttrFireInterval1, tmp, 8, YES);
            for (int i = 0; i < n; ++i) {
                if (!ioOffsets->attrFireIntervalScaleOffset) ioOffsets->attrFireIntervalScaleOffset = tmp[i];
                FFAddUniqueTuningOff(ioOffsets->attrFireIntervalOffsets, &ioOffsets->attrFireIntervalCount, tmp[i]);
            }
        }
        if (ioOffsets->fnAttrFireInterval1Set) {
            int n = FFExtractMethodFloatOffsetsFollowTailMode(ioOffsets->fnAttrFireInterval1Set, tmp, 8, YES);
            for (int i = 0; i < n; ++i) {
                if (!ioOffsets->attrFireIntervalScaleOffset) ioOffsets->attrFireIntervalScaleOffset = tmp[i];
                FFAddUniqueTuningOff(ioOffsets->attrFireIntervalOffsets, &ioOffsets->attrFireIntervalCount, tmp[i]);
            }
        }
        if (ioOffsets->fnAttrFireInterval2) {
            int n = FFExtractMethodFloatOffsetsFollowTailMode(ioOffsets->fnAttrFireInterval2, tmp, 8, YES);
            for (int i = 0; i < n; ++i) {
                if (!ioOffsets->attrFireIntervalScaleTwoOffset) ioOffsets->attrFireIntervalScaleTwoOffset = tmp[i];
                FFAddUniqueTuningOff(ioOffsets->attrFireIntervalOffsets, &ioOffsets->attrFireIntervalCount, tmp[i]);
            }
        }
        if (ioOffsets->fnAttrFireIntervalSkill) {
            int n = FFExtractMethodFloatOffsetsFollowTailMode(ioOffsets->fnAttrFireIntervalSkill, tmp, 8, YES);
            for (int i = 0; i < n; ++i) {
                FFAddUniqueTuningOff(ioOffsets->attrFireIntervalOffsets, &ioOffsets->attrFireIntervalCount, tmp[i]);
            }
        }
    }
    if (ioOffsets->attrScatterCount == 0 && ioOffsets->fnAttrScatterRate) {
        int n = FFExtractMethodFloatOffsetsFollowTailMode(ioOffsets->fnAttrScatterRate, tmp, 8, YES);
        for (int i = 0; i < n; ++i) {
            if (!ioOffsets->attrScatterRateOffset) ioOffsets->attrScatterRateOffset = tmp[i];
            FFAddUniqueTuningOff(ioOffsets->attrScatterOffsets, &ioOffsets->attrScatterCount, tmp[i]);
        }
    }

    if (ioOffsets->weaponFireIntervalCount == 0) {
        const uint64_t wpnFi[2] = {ioOffsets->fnWpnFireInterval1, ioOffsets->fnWpnFireInterval2};
        for (int m = 0; m < 2; ++m) {
            if (!wpnFi[m]) continue;
            int n = FFExtractMethodFloatOffsetsFollowTailMode(wpnFi[m], tmp, 8, YES);
            for (int i = 0; i < n; ++i) {
                if (tmp[i] >= 0x10 && tmp[i] < 0x1200) {
                    FFAddUniqueTuningOff(ioOffsets->weaponFireIntervalOffsets, &ioOffsets->weaponFireIntervalCount, tmp[i]);
                }
            }
        }
    }
    if (ioOffsets->weaponScatterCount == 0 && ioOffsets->fnWpnScatter) {
        int n = FFExtractMethodFloatOffsetsFollowTailMode(ioOffsets->fnWpnScatter, tmp, 8, YES);
        for (int i = 0; i < n; ++i) {
            if (tmp[i] >= 0x10 && tmp[i] < 0x1200) {
                FFAddUniqueTuningOff(ioOffsets->weaponScatterOffsets, &ioOffsets->weaponScatterCount, tmp[i]);
            }
        }
    }
    if (ioOffsets->fnWpnGunFeelGetter) {
        uint32_t gfOff = FFExtractGetterFieldOffset(ioOffsets->fnWpnGunFeelGetter, NO, YES);
        if (gfOff >= 0x100 && gfOff < 0x1000) {
            ioOffsets->weaponGunFeelOffset = gfOff;
        }
    }

    uint32_t newAttrs = ioOffsets->attrFireIntervalCount + ioOffsets->attrScatterCount;
    uint32_t newWpn = ioOffsets->weaponFireIntervalCount + ioOffsets->weaponScatterCount;
    BOOL changed = (newAttrs != prevAttrs) || (newWpn != prevWpn) || (ioOffsets->weaponGunFeelOffset != prevGfOff);

    BOOL hasAttrs = (ioOffsets->attrFireIntervalCount > 0 || ioOffsets->attrScatterCount > 0);
    BOOL hasWpn = (ioOffsets->weaponFireIntervalCount > 0 || ioOffsets->weaponScatterCount > 0);
    ioOffsets->hasFullCombatTunings = (ioOffsets->completeDynamic && hasAttrs && hasWpn);
    if (ioOffsets->hasFullCombatTunings) {
        ioOffsets->resolvedSourceSummary = @"Động (Full)";
    }

    if (changed) {
        FFLog(logger, @"[CombatProbe] attr(%u/%u fi1=%#x fi2=%#x sc=%#x) wpn(%u/%u) gfOff=%#x full=%d",
              ioOffsets->attrFireIntervalCount, ioOffsets->attrScatterCount,
              ioOffsets->attrFireIntervalScaleOffset, ioOffsets->attrFireIntervalScaleTwoOffset,
              ioOffsets->attrScatterRateOffset,
              ioOffsets->weaponFireIntervalCount, ioOffsets->weaponScatterCount,
              ioOffsets->weaponGunFeelOffset, ioOffsets->hasFullCombatTunings ? 1 : 0);
        if (ioOffsets->completeDynamic && procInfo->hasUUID) {
            FFSaveCachedOffsets(procInfo->unityFrameworkUUID, ioOffsets);
        }
    }
    return changed;
}
