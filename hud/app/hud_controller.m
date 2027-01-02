#import "hud_controller.h"
#import "ff_proc_mem.h"
#import "ff_dynamic_offsets.h"
#import "ff_scene_reader.h"
#import "hud_renderer.h"
#import "sb_overlay_bridge.h"

#import "krw.h"
#import "krw_private.h"
#import "demo_target.h"
#import "bulk_session_lease.h"
#import "rc_compat.h"
#import "remotecall.h"

#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <pthread.h>
#import <signal.h>
#import <stdatomic.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

static dispatch_queue_t gWorkQueue = nil;
static dispatch_queue_t gGameQueue = nil;
static dispatch_queue_t gMetaQueue = nil;
static const void * const kWorkQueueKey = &kWorkQueueKey;
static const void * const kGameQueueKey = &kGameQueueKey;
static const void * const kMetaQueueKey = &kMetaQueueKey;
static dispatch_source_t gTickTimer = nil;
static AVAudioEngine *gAudioEngine = nil;
static AVAudioPlayerNode *gAudioPlayer = nil;
static AVAudioPCMBuffer *gSilentBuffer = nil;

static pthread_mutex_t gSettingsLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t gOffsetsLock = PTHREAD_MUTEX_INITIALIZER;
static FFHUDSettings gSettings;
static atomic_bool gMetaProbeBusy = false;
static atomic_bool gLocalFiringNow = false;
static atomic_uint gMetaEpoch = 0;

static FFHUDSettings AstraCopySettingsSnapshot(void) {
    pthread_mutex_lock(&gSettingsLock);
    FFHUDSettings copy = gSettings;
    pthread_mutex_unlock(&gSettingsLock);
    return copy;
}

static void AstraStoreSettings(FFHUDSettings s) {
    s.silentAimEnabled = (BOOL)(s.silentAimEnabled && !s.aimEnabled);
    pthread_mutex_lock(&gSettingsLock);
    gSettings = s;
    pthread_mutex_unlock(&gSettingsLock);
}

static void AstraEnsureQueues(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gWorkQueue = dispatch_queue_create("com.astra.hud.worker", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(gWorkQueue, kWorkQueueKey, (void *)kWorkQueueKey, NULL);
        gGameQueue = dispatch_queue_create("com.astra.hud.game", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(gGameQueue, kGameQueueKey, (void *)kGameQueueKey, NULL);
        gMetaQueue = dispatch_queue_create("com.astra.hud.meta", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(gMetaQueue, kMetaQueueKey, (void *)kMetaQueueKey, NULL);
    });
}
static FFTargetProcessInfo gGameProc;
static FFGameOffsets gGameOffsets;
static CGFloat gCachedScreenScale = 3.0;
static atomic_bool gRunning = false;
static atomic_bool gPaused = false;
static atomic_bool gLastFrameBlank = true;
static uint64_t gLoopCounter = 0;
static uint64_t gLastGamePollTick = 0;
static BOOL gKRWReady = NO;
static atomic_bool gHasValidOffsets = false;
static BOOL gHasMetadataOffsets = NO;
static BOOL gHasCompleteDynamicOffsets = NO;
static int gMetaWaitCount = 0;
static int gLobbyMetaAttempts = 0;
static int gInMatchMetaAttempts = 0;
static uint64_t gLastLobbyMetaMs = 0;
static uint64_t gLastInMatchMetaMs = 0;
static int gLobbyStagnantAttempts = 0;
static int gInMatchStagnantAttempts = 0;
static pid_t gOffsetsPID = -1;
static uint64_t gOffsetsUFBase = 0;
static pid_t gResolvedPID = -1;
static uint8_t gResolvedUUID[16] = {0};

static atomic_bool gGameAttached = false;
static atomic_bool gLastInMatch = false;
static atomic_int gLastEnemies = 0;
static atomic_bool gTestOverlayActive = false;
static atomic_bool gDidAutoDumpMatch = false;
static atomic_bool gDidAutoDumpZeroEnemies = false;
static pid_t gDidAutoDumpPID = -1;
static pid_t gConfirmedFacadePID = -1;
static int gAutoRescanCount = 0;
static uint64_t gLastRescanMs = 0;
static uint64_t gLastTlbFlushMs = 0;
static int32_t gFacadeZeroCount = 0;
static atomic_int gMatchMissCount = 0;
static atomic_int gInMatchEmptyDrawCount = 0;
static atomic_int gLastRawPlayers = 0;
static char gLastSceneDbg[48] = {0};
static char gLastLoggedDbg[48] = {0};
static int gLastLoggedInMatch = -1;
static _Atomic float gLastFOV = 60.0f;
static _Atomic NSInteger gEffOrientation = 1;
static _Atomic double gPortraitW = 390.0;
static _Atomic double gPortraitH = 844.0;
static _Atomic double gLogicalW = 390.0;
static _Atomic double gLogicalH = 844.0;
static atomic_bool gGameTickBusy = false;
static BOOL gLoggedProcMissOnce = NO;
static BOOL gLoggedModErrOnce = NO;

static AstraStatusCallback gOnStatus = nil;
static AstraConfigSyncCallback gOnConfigSync = nil;
static AstraLogCallback gOnLog = nil;

static dispatch_source_t gSigTermSrc = nil;
static dispatch_source_t gSigIntSrc = nil;
static dispatch_source_t gSigHupSrc = nil;

static void AstraMergeTuningArrayCap(uint32_t *dstArr, uint32_t *dstCount,
                                     const uint32_t *srcArr, uint32_t srcCount,
                                     uint32_t maxCap) {
    uint32_t cnt = *dstCount;
    if (cnt > maxCap) cnt = maxCap;
    for (uint32_t i = 0; i < srcCount && i < maxCap; ++i) {
        uint32_t v = srcArr[i];
        if (v == 0) continue;
        BOOL exists = NO;
        for (uint32_t j = 0; j < cnt; ++j) {
            if (dstArr[j] == v) { exists = YES; break; }
        }
        if (!exists && cnt < maxCap) {
            dstArr[cnt++] = v;
        }
    }
    *dstCount = cnt;
}

static void AstraMergeTuningArray(uint32_t *dstArr, uint32_t *dstCount,
                                  const uint32_t *srcArr, uint32_t srcCount) {
    AstraMergeTuningArrayCap(dstArr, dstCount, srcArr, srcCount, FF_MAX_TUNING_OFFSETS);
}

static BOOL AstraMergeResolvedOffsets(FFGameOffsets *dst, const FFGameOffsets *src, BOOL ufBaseChanged) {
    if (!dst || !src || !src->valid) return NO;
    if (!dst->valid) {
        *dst = *src;
        return YES;
    }

    FFGameOffsets before = *dst;
    FFGameOffsets m = *dst;
    int dstScore = (dst->hasCoreTypeDefs ? 1 : 0) +
                   (dst->hasMatchCollections ? 1 : 0) +
                   (dst->hasVerifiedTypeInfos ? 1 : 0) +
                   (dst->hasGunFeelTunings ? 1 : 0);
    int srcScore = (src->hasCoreTypeDefs ? 1 : 0) +
                   (src->hasMatchCollections ? 1 : 0) +
                   (src->hasVerifiedTypeInfos ? 1 : 0) +
                   (src->hasGunFeelTunings ? 1 : 0);

    m.valid = YES;
    m.fromDynamicResolver = (dst->fromDynamicResolver || src->fromDynamicResolver) ? YES : NO;
    m.hasCoreTypeDefs = (dst->hasCoreTypeDefs || src->hasCoreTypeDefs) ? YES : NO;
    m.hasMatchCollections = (dst->hasMatchCollections || src->hasMatchCollections) ? YES : NO;
    m.hasVerifiedTypeInfos = (dst->hasVerifiedTypeInfos || src->hasVerifiedTypeInfos) ? YES : NO;
    m.hasGunFeelTunings = (dst->hasGunFeelTunings || src->hasGunFeelTunings) ? YES : NO;
    m.hasFullCombatTunings = (dst->hasFullCombatTunings || src->hasFullCombatTunings) ? YES : NO;

    if (src->resolvedAttrTid != 0 && src->resolvedAttrTid != UINT32_MAX) m.resolvedAttrTid = src->resolvedAttrTid;
    if (src->resolvedWeaponTid != 0 && src->resolvedWeaponTid != UINT32_MAX) m.resolvedWeaponTid = src->resolvedWeaponTid;
    if (src->resolvedGunFeelTid != 0 && src->resolvedGunFeelTid != UINT32_MAX) m.resolvedGunFeelTid = src->resolvedGunFeelTid;

    if (src->fromDynamicResolver) {
        if (src->cameraManagerRVA) m.cameraManagerRVA = src->cameraManagerRVA;
        if (src->cameraManagerVecRVA) m.cameraManagerVecRVA = src->cameraManagerVecRVA;
        if (src->instanceIdFlagRVA) m.instanceIdFlagRVA = src->instanceIdFlagRVA;
        if (src->instanceIdOpenHashRVA) m.instanceIdOpenHashRVA = src->instanceIdOpenHashRVA;
        if (src->instanceIdTreeRVA) m.instanceIdTreeRVA = src->instanceIdTreeRVA;
        if (src->cameraWorldToCamOffset) m.cameraWorldToCamOffset = src->cameraWorldToCamOffset;
        if (src->cameraProjectionOffset) m.cameraProjectionOffset = src->cameraProjectionOffset;
        if (src->cameraFieldOfViewOffset) m.cameraFieldOfViewOffset = src->cameraFieldOfViewOffset;
        if (src->cameraDirtyFlagsOffset) m.cameraDirtyFlagsOffset = src->cameraDirtyFlagsOffset;
        if (src->transformDataOffset) m.transformDataOffset = src->transformDataOffset;
        if (src->transformIndexOffset) m.transformIndexOffset = src->transformIndexOffset;
    }

    if (src->hasVerifiedTypeInfos || (!dst->hasVerifiedTypeInfos && src->fromDynamicResolver)) {
        if (src->gameFacadeTypeInfoRVA) m.gameFacadeTypeInfoRVA = src->gameFacadeTypeInfoRVA;
        if (src->matchGameTypeInfoRVA) m.matchGameTypeInfoRVA = src->matchGameTypeInfoRVA;
        if (src->baseGameTypeInfoRVA) m.baseGameTypeInfoRVA = src->baseGameTypeInfoRVA;
        if (src->playerTypeInfoRVA) m.playerTypeInfoRVA = src->playerTypeInfoRVA;
        if (src->weaponTypeInfoRVA) m.weaponTypeInfoRVA = src->weaponTypeInfoRVA;
        if (src->il2cppClassStaticFieldsOffset) m.il2cppClassStaticFieldsOffset = src->il2cppClassStaticFieldsOffset;
        if (src->il2cppClassNameOffset) m.il2cppClassNameOffset = src->il2cppClassNameOffset;
    }
    if (src->weaponTypeInfoRVA && m.weaponTypeInfoRVA == 0) {
        m.weaponTypeInfoRVA = src->weaponTypeInfoRVA;
    }

    if (src->hasMatchCollections) {
        if (src->matchLocalPlayerOffset) m.matchLocalPlayerOffset = src->matchLocalPlayerOffset;
        if (src->matchPlayerDictCount > 0) {
            m.matchPlayerDictCount = src->matchPlayerDictCount;
            memcpy(m.matchPlayerDictOffsets, src->matchPlayerDictOffsets, sizeof(m.matchPlayerDictOffsets));
            memcpy(m.matchPlayerDictEntryStrides, src->matchPlayerDictEntryStrides, sizeof(m.matchPlayerDictEntryStrides));
            memcpy(m.matchPlayerDictValueOffsets, src->matchPlayerDictValueOffsets, sizeof(m.matchPlayerDictValueOffsets));
        }
        if (src->matchPlayerListCount > 0) {
            m.matchPlayerListCount = src->matchPlayerListCount;
            memcpy(m.matchPlayerListOffsets, src->matchPlayerListOffsets, sizeof(m.matchPlayerListOffsets));
        }
        if (src->matchPlayerHashSetCount > 0) {
            m.matchPlayerHashSetCount = src->matchPlayerHashSetCount;
            memcpy(m.matchPlayerHashSetOffsets, src->matchPlayerHashSetOffsets, sizeof(m.matchPlayerHashSetOffsets));
        }
    }

    BOOL takeCore = !dst->hasCoreTypeDefs || src->completeDynamic || (src->hasCoreTypeDefs && srcScore >= dstScore);
#define ASTRA_MERGE_U32(f) do { if (src->f != 0 && (takeCore || m.f == 0)) m.f = src->f; } while (0)
    ASTRA_MERGE_U32(gameFacadeCurrentMatchGameOffset);
    ASTRA_MERGE_U32(matchGameMatchOffset);
    ASTRA_MERGE_U32(matchGameCamControllerOffset);
    ASTRA_MERGE_U32(matchGameReplicationEntitiesOffset);
    ASTRA_MERGE_U32(camControllerGameCameraOffset);
    ASTRA_MERGE_U32(camControllerListOffset);
    ASTRA_MERGE_U32(camControllerTypeIndexOffset);
    ASTRA_MERGE_U32(camControllerFollowCamOffset);
    ASTRA_MERGE_U32(camControllerCachedTransformOffset);
    ASTRA_MERGE_U32(followCamBackOffset);
    ASTRA_MERGE_U32(followCamFOVOffset);
    ASTRA_MERGE_U32(followCamNeedUpdateOffset);
    ASTRA_MERGE_U32(followCamFovLerpOffset);
    ASTRA_MERGE_U32(fovLerpActiveOffset);
    ASTRA_MERGE_U32(fovLerpCurOffset);
    ASTRA_MERGE_U32(fovLerpDestOffset);
    ASTRA_MERGE_U32(fovLerpSpeedOffset);

    ASTRA_MERGE_U32(playerPRIDataPoolOffset);
    ASTRA_MERGE_U32(priDataPoolDatasOffset);
    ASTRA_MERGE_U32(priDataValueOffset);
    ASTRA_MERGE_U32(playerAttributesOffset);
    ASTRA_MERGE_U32(playerAimAssistOffset);
    ASTRA_MERGE_U32(camBaseSpringRecoilOffset);
    ASTRA_MERGE_U32(camBaseShakeCtrlOffset);
    ASTRA_MERGE_U32(attrFireIntervalScaleOffset);
    ASTRA_MERGE_U32(attrFireIntervalScaleTwoOffset);
    ASTRA_MERGE_U32(attrScatterRateOffset);
    ASTRA_MERGE_U32(odcgFloatOffset);
    ASTRA_MERGE_U32(attackableIsDeadOffset);
    ASTRA_MERGE_U32(playerIsReallyDeadOffset);
    ASTRA_MERGE_U32(playerNickNameOffset);
    ASTRA_MERGE_U32(playerTeamIndexOffset);
    ASTRA_MERGE_U32(playerUserIDOffset);
    ASTRA_MERGE_U32(playerTeamByteOffset);
    ASTRA_MERGE_U32(playerIsClientBotOffset);
    ASTRA_MERGE_U32(playerIsSamoAIOffset);
    ASTRA_MERGE_U32(playerIsHangUpBotOffset);
    ASTRA_MERGE_U32(playerFrozenKnockDownOffset);
    ASTRA_MERGE_U32(playerKnockDownBleedGSOffset);
    ASTRA_MERGE_U32(playerPhsxDataOffset);
    ASTRA_MERGE_U32(playerHeadTFOffset);
    ASTRA_MERGE_U32(playerEnableUserControlOffset);
    ASTRA_MERGE_U32(playerIsAuxAimingOffset);
    ASTRA_MERGE_U32(playerIsVisibleFlagOffset);
    ASTRA_MERGE_U32(playerIsLocalFlagOffset);
    ASTRA_MERGE_U32(playerFollowCamOffset);
    ASTRA_MERGE_U32(playerMainCamTransformOffset);
    ASTRA_MERGE_U32(playerAimRotationOffset);
    ASTRA_MERGE_U32(playerAuxAimRotOffset);
    ASTRA_MERGE_U32(playerPrevAimRotOffset);
    ASTRA_MERGE_U32(playerCurrentAimRotOffset);
    ASTRA_MERGE_U32(playerTargetAimRotOffset);
    ASTRA_MERGE_U32(playerAimLerpTimestampOffset);
    ASTRA_MERGE_U32(playerAimLerpFlagOffset);
    ASTRA_MERGE_U32(playerSightCameraRotOffset);
    ASTRA_MERGE_U32(gblbSightFlagOffset);
    ASTRA_MERGE_U32(gblbHipFlagOffset);
    ASTRA_MERGE_U32(gblbTargetPosOffset);
    ASTRA_MERGE_U32(gblbDurationOffset);
    ASTRA_MERGE_U32(gblbElapsedOffset);
    ASTRA_MERGE_U32(playerUserControlHandlerOffset);
    ASTRA_MERGE_U32(playerActiveWeaponOffset);
    ASTRA_MERGE_U32(playerActiveUISightingWeaponOffset);
    ASTRA_MERGE_U32(playerItemMgrOffset);
    ASTRA_MERGE_U32(uchRawDataCacheOffset);
    ASTRA_MERGE_U32(uchCachedButtonsOffset);
    ASTRA_MERGE_U32(vbLastPressedFrameOffset);
    ASTRA_MERGE_U32(vbReleasedFrameOffset);
    ASTRA_MERGE_U32(vbPressedOffset);
    ASTRA_MERGE_U32(itemMgrMainItemOffset);
    ASTRA_MERGE_U32(itemMgrAltItemOffset);
    ASTRA_MERGE_U32(itemMgrUseAltFlagOffset);
    ASTRA_MERGE_U32(weaponStateMgrOffset);
    ASTRA_MERGE_U32(weaponStateCurFiringOffset);
    ASTRA_MERGE_U32(weaponIsSightingOffset);
    ASTRA_MERGE_U32(playerIsFiringOffset);
    ASTRA_MERGE_U32(playerLastFireTimeOffset);
    ASTRA_MERGE_U32(playerAvatarManagerOffset);
    ASTRA_MERGE_U32(avatarMgrRendererDictOffset);
    ASTRA_MERGE_U32(avatarMgrVisibleOffset);
    ASTRA_MERGE_U32(rendererVisibleByteOffset);
    ASTRA_MERGE_U32(rendererVisibleBitMask);
    ASTRA_MERGE_U32(rendererSceneHandleOffset);
    ASTRA_MERGE_U32(followCamRotationOffset);
    ASTRA_MERGE_U32(transformNodeTransformOffset);
    ASTRA_MERGE_U32(entityCachedTransformDictOffset);
    ASTRA_MERGE_U32(spineChestOffset);
    ASTRA_MERGE_U32(playerBoneResolverOffset);
    ASTRA_MERGE_U32(boneResolverDictOffset);

    ASTRA_MERGE_U32(playerLastUpdateAimingTimeOffset);
    ASTRA_MERGE_U32(playerLastAimInfoOffset);
    ASTRA_MERGE_U32(playerAuxAimInfoOffset);
    ASTRA_MERGE_U32(playerLastAimAdjustedOffset);
    ASTRA_MERGE_U32(playerAimAdjustWaitFlagOffset);
    ASTRA_MERGE_U32(playerForceUpdateAimingFlagOffset);
    ASTRA_MERGE_U32(playerLastAimTargetOffset);
    ASTRA_MERGE_U32(playerEAimAssistOffset);
    ASTRA_MERGE_U32(playerHeadColliderOffset);
    ASTRA_MERGE_U32(aimAssistHeuristicOffset);
    ASTRA_MERGE_U32(heuristicTargetEntityOffset);
    ASTRA_MERGE_U32(aimInfoGameObjOffset);
    ASTRA_MERGE_U32(aimInfoColliderOffset);
    ASTRA_MERGE_U32(aimInfoPointOffset);
    ASTRA_MERGE_U32(aimInfoNormalOffset);
    ASTRA_MERGE_U32(aimInfoStartPosOffset);
    ASTRA_MERGE_U32(aimInfoTraceVecOffset);
    ASTRA_MERGE_U32(aimInfoHitPartOffset);
    ASTRA_MERGE_U32(aimInfoDistanceOffset);

    ASTRA_MERGE_U32(weaponMmekOffset);
    ASTRA_MERGE_U32(weaponStateObjOffset);
    ASTRA_MERGE_U32(weaponStateIsFiringOffset);
    ASTRA_MERGE_U32(weaponSubStatOffset);
    ASTRA_MERGE_U32(weaponHitInfoOffset);
    ASTRA_MERGE_U32(bmpiUseLastAimOffset);
    ASTRA_MERGE_U32(weaponTssFireIntervalOffset);
    ASTRA_MERGE_U32(weaponTssScatterOffset);
    ASTRA_MERGE_U32(mmekAimInfoOffset);
    ASTRA_MERGE_U32(mmekOriginOffset);
    ASTRA_MERGE_U32(weaponGunFeelOffset);
    ASTRA_MERGE_U32(playerRecoilTimer1Offset);
    ASTRA_MERGE_U32(playerRecoilTimer2Offset);
    ASTRA_MERGE_U32(attrIsAmmoFreeOffset);
    ASTRA_MERGE_U32(attrReloadNoConsumeOffset);
    ASTRA_MERGE_U32(attrShootNoReloadOffset);
    ASTRA_MERGE_U32(weaponCurAmmoOffset);
    ASTRA_MERGE_U32(weaponAimVtableOffset);
    ASTRA_MERGE_U32(weaponScatterVtableOffset);
    ASTRA_MERGE_U32(weaponScatterKglVtableOffset);
    ASTRA_MERGE_U32(weaponScatterLoejVtableOffset);
    ASTRA_MERGE_U32(attrReloadScaleOffset);

    ASTRA_MERGE_U32(springPosMagOffset);
    ASTRA_MERGE_U32(springPosActiveOffset);
    ASTRA_MERGE_U32(springOscActiveOffset);
    ASTRA_MERGE_U32(springOscVecOffset);
    ASTRA_MERGE_U32(springRotActiveOffset);
    ASTRA_MERGE_U32(springRotAngleOffset);
    ASTRA_MERGE_U32(springRotVelOffset);
    ASTRA_MERGE_U32(shakeCtrlActiveOffset);
    ASTRA_MERGE_U32(shakeCtrlCurOffset);

    ASTRA_MERGE_U32(iceWallLevelIceWallOffset);
    ASTRA_MERGE_U32(levelIceWallPosOffset);
    ASTRA_MERGE_U32(levelIceWallRotOffset);
    ASTRA_MERGE_U32(levelIceWallOwnerOffset);
#undef ASTRA_MERGE_U32

    for (NSUInteger i = 0; i < FFBoneCount; ++i) {
        if (src->boneOffsets[i] != 0 && (takeCore || m.boneOffsets[i] == 0)) {
            m.boneOffsets[i] = src->boneOffsets[i];
            m.boneIsRawTransform[i] = src->boneIsRawTransform[i];
        }
        if (src->eagerBoneOffsets[i] != 0 && (takeCore || m.eagerBoneOffsets[i] == 0)) {
            m.eagerBoneOffsets[i] = src->eagerBoneOffsets[i];
        }
    }

    if (src->weaponSubStatFloatCount > 0 &&
        (m.weaponSubStatFloatCount <= 1 || src->weaponSubStatFloatCount > m.weaponSubStatFloatCount ||
         (src->completeDynamic && src->weaponSubStatFloatCount >= m.weaponSubStatFloatCount))) {
        m.weaponSubStatFloatCount = (src->weaponSubStatFloatCount <= FF_MAX_TUNING_OFFSETS)
            ? src->weaponSubStatFloatCount : FF_MAX_TUNING_OFFSETS;
        memcpy(m.weaponSubStatFloatOffsets, src->weaponSubStatFloatOffsets,
               m.weaponSubStatFloatCount * sizeof(uint32_t));
    }

#define ASTRA_MERGE_FN(fn) do { if (ufBaseChanged) m.fn = src->fn; else if (src->fn != 0) m.fn = src->fn; } while (0)
    ASTRA_MERGE_FN(fnAttrFireInterval1);
    ASTRA_MERGE_FN(fnAttrFireInterval1Set);
    ASTRA_MERGE_FN(fnAttrFireInterval2);
    ASTRA_MERGE_FN(fnAttrFireIntervalSkill);
    ASTRA_MERGE_FN(fnAttrScatterRate);
    ASTRA_MERGE_FN(fnWpnFireInterval1);
    ASTRA_MERGE_FN(fnWpnFireInterval2);
    ASTRA_MERGE_FN(fnWpnScatter);
    ASTRA_MERGE_FN(fnWpnScatter2);
    ASTRA_MERGE_FN(fnWpnScatter3);
    ASTRA_MERGE_FN(fnWpnScatter4);
    ASTRA_MERGE_FN(fnWpnGunFeelGetter);
    ASTRA_MERGE_FN(fnBmpiFireInterval1);
    ASTRA_MERGE_FN(fnBmpiFireInterval2);
    ASTRA_MERGE_FN(fnBmpiScatter);
    ASTRA_MERGE_FN(fnJkcdFireInterval1);
    ASTRA_MERGE_FN(fnJkcdFireInterval2);
    ASTRA_MERGE_FN(fnJkcdScatter);
    ASTRA_MERGE_FN(fnCbepFireInterval1);
    ASTRA_MERGE_FN(fnAttrGetIsAmmoFree);
    ASTRA_MERGE_FN(fnAttrSetIsAmmoFree);
    ASTRA_MERGE_FN(fnWpnGetCurAmmo);
    ASTRA_MERGE_FN(fnWpnSetCurAmmo);
    ASTRA_MERGE_FN(weaponOrigAimFn);
    ASTRA_MERGE_FN(weaponLgbkFn);
    ASTRA_MERGE_FN(weaponOrigScatterFn);
    ASTRA_MERGE_FN(weaponOrigScatterKglFn);
    ASTRA_MERGE_FN(weaponOrigScatterLoejFn);
    ASTRA_MERGE_FN(zeroFloatGadgetFn);
    ASTRA_MERGE_FN(fnAttrGetReloadScale);
    ASTRA_MERGE_FN(fnPlayerReloadWeapon);
#undef ASTRA_MERGE_FN

    // Merge the 5 silentGadget fields atomically so silentGadgetFn can never separate from silentGadgetMode/staticTiRVA
    if (ufBaseChanged) {
        m.silentGadgetFn = 0;
        m.silentGadgetMode = 0;
        m.silentGadgetPtrOff = 0;
        m.silentGadgetVecOff = 0;
        m.silentGadgetStaticTiRVA = 0;
    }
    BOOL srcGadgetValid = (src->silentGadgetFn != 0 &&
                           src->silentGadgetMode >= 1 && src->silentGadgetMode <= 3 &&
                           !(src->silentGadgetMode == 1 &&
                             src->silentGadgetVecOff >= 0x568U && src->silentGadgetVecOff < 0x5a8U) &&
                           (src->silentGadgetMode != 3 || src->silentGadgetStaticTiRVA != 0));
    BOOL curGadgetValid = (m.silentGadgetFn != 0 &&
                           m.silentGadgetMode >= 1 && m.silentGadgetMode <= 3 &&
                           !(m.silentGadgetMode == 1 &&
                             m.silentGadgetVecOff >= 0x568U && m.silentGadgetVecOff < 0x5a8U) &&
                           (m.silentGadgetMode != 3 || m.silentGadgetStaticTiRVA != 0));
    if (!curGadgetValid) {
        m.silentGadgetFn = 0;
        m.silentGadgetMode = 0;
        m.silentGadgetPtrOff = 0;
        m.silentGadgetVecOff = 0;
        m.silentGadgetStaticTiRVA = 0;
    }
    if (srcGadgetValid &&
        (!curGadgetValid || (m.silentGadgetMode == 1 && src->silentGadgetMode == 3))) {
        m.silentGadgetFn = src->silentGadgetFn;
        m.silentGadgetMode = src->silentGadgetMode;
        m.silentGadgetPtrOff = src->silentGadgetPtrOff;
        m.silentGadgetVecOff = src->silentGadgetVecOff;
        m.silentGadgetStaticTiRVA = src->silentGadgetStaticTiRVA;
    }
    if (src->reloadScaleIsFdiv != 0 && (takeCore || m.reloadScaleIsFdiv == 0)) {
        m.reloadScaleIsFdiv = src->reloadScaleIsFdiv;
    }
    if (src->fnAttrGetReloadScale && (ufBaseChanged || m.fnAttrGetReloadScale == 0)) {
        m.fnAttrGetReloadScale = src->fnAttrGetReloadScale;
    }
    if (src->fnAttrAddReloadScale && (ufBaseChanged || m.fnAttrAddReloadScale == 0)) {
        m.fnAttrAddReloadScale = src->fnAttrAddReloadScale;
    }
    if (src->fnPlayerReloadWeapon && (ufBaseChanged || m.fnPlayerReloadWeapon == 0)) {
        m.fnPlayerReloadWeapon = src->fnPlayerReloadWeapon;
    }
    if (src->mmekScatterVtableOff1 && (takeCore || m.mmekScatterVtableOff1 == 0)) {
        m.mmekScatterVtableOff1 = src->mmekScatterVtableOff1;
    }
    if (src->mmekScatterVtableOff2 && (takeCore || m.mmekScatterVtableOff2 == 0)) {
        m.mmekScatterVtableOff2 = src->mmekScatterVtableOff2;
    }
    if (src->mmekOrigScatterFn1 && (ufBaseChanged || m.mmekOrigScatterFn1 == 0)) {
        m.mmekOrigScatterFn1 = src->mmekOrigScatterFn1;
    }
    if (src->mmekOrigScatterFn2 && (ufBaseChanged || m.mmekOrigScatterFn2 == 0)) {
        m.mmekOrigScatterFn2 = src->mmekOrigScatterFn2;
    }
    if (src->voidRetGadgetFn && (ufBaseChanged || m.voidRetGadgetFn == 0)) {
        m.voidRetGadgetFn = src->voidRetGadgetFn;
    }
    if (src->gameVarDefTiRVA != 0 && (ufBaseChanged || m.gameVarDefTiRVA == 0)) {
        m.gameVarDefTiRVA = src->gameVarDefTiRVA;
    }
    if (src->gameVarFireIntervalLowerBound >= 0.30f && src->gameVarFireIntervalLowerBound <= 0.98f &&
        (src->gameVarDefTiRVA != 0 || m.gameVarFireIntervalLowerBound <= 0.0f)) {
        m.gameVarFireIntervalLowerBound = src->gameVarFireIntervalLowerBound;
    }
    if (src->gameVarTakeDmgFireIntervalCheck >= 0.30f && src->gameVarTakeDmgFireIntervalCheck <= 1.50f &&
        (src->gameVarDefTiRVA != 0 || m.gameVarTakeDmgFireIntervalCheck <= 0.0f)) {
        m.gameVarTakeDmgFireIntervalCheck = src->gameVarTakeDmgFireIntervalCheck;
    }

    AstraMergeTuningArray(m.attrFireIntervalOffsets, &m.attrFireIntervalCount,
                          src->attrFireIntervalOffsets, src->attrFireIntervalCount);
    AstraMergeTuningArray(m.attrScatterOffsets, &m.attrScatterCount,
                          src->attrScatterOffsets, src->attrScatterCount);
    AstraMergeTuningArrayCap(m.attrScatterObjOffsets, &m.attrScatterObjCount,
                             src->attrScatterObjOffsets, src->attrScatterObjCount, 8);
    AstraMergeTuningArray(m.attrRecoilOffsets, &m.attrRecoilCount,
                          src->attrRecoilOffsets, src->attrRecoilCount);
    AstraMergeTuningArray(m.weaponFireIntervalOffsets, &m.weaponFireIntervalCount,
                          src->weaponFireIntervalOffsets, src->weaponFireIntervalCount);
    AstraMergeTuningArray(m.weaponScatterOffsets, &m.weaponScatterCount,
                          src->weaponScatterOffsets, src->weaponScatterCount);
    AstraMergeTuningArray(m.weaponRecoilOffsets, &m.weaponRecoilCount,
                          src->weaponRecoilOffsets, src->weaponRecoilCount);
    AstraMergeTuningArray(m.weaponSubStatScatterOffsets, &m.weaponSubStatScatterCount,
                          src->weaponSubStatScatterOffsets, src->weaponSubStatScatterCount);
    AstraMergeTuningArray(m.gunFeelRecoilOffsets, &m.gunFeelRecoilCount,
                          src->gunFeelRecoilOffsets, src->gunFeelRecoilCount);
    AstraMergeTuningArray(m.gunFeelScatterOffsets, &m.gunFeelScatterCount,
                          src->gunFeelScatterOffsets, src->gunFeelScatterCount);

    m.hasGunFeelTunings = (m.gunFeelRecoilCount > 0 || m.gunFeelScatterCount > 0) ? YES : NO;
    m.completeDynamic = (m.fromDynamicResolver &&
                         m.hasCoreTypeDefs && m.hasMatchCollections &&
                         m.hasVerifiedTypeInfos && m.hasGunFeelTunings &&
                         m.playerLastUpdateAimingTimeOffset && m.playerAimAdjustWaitFlagOffset &&
                         m.playerForceUpdateAimingFlagOffset && m.weaponHitInfoOffset &&
                         m.bmpiUseLastAimOffset && m.weaponTssFireIntervalOffset &&
                         m.weaponTssScatterOffset && m.weaponSubStatOffset &&
                         m.weaponSubStatFloatCount > 0 && m.weaponGunFeelOffset) ? YES : NO;
    BOOL hasAttrs = (m.attrFireIntervalCount > 0 && (m.attrScatterCount > 0 || m.attrScatterObjCount > 0));
    BOOL hasWpn = (m.weaponFireIntervalCount > 0 || m.weaponScatterCount > 0 || m.weaponSubStatScatterCount > 0);
    m.hasFullCombatTunings = (m.completeDynamic && hasAttrs && hasWpn && m.hasGunFeelTunings) ? YES : NO;

    if (m.hasFullCombatTunings) {
        m.resolvedSourceSummary = @"Động (Full)";
    } else if (m.completeDynamic) {
        m.resolvedSourceSummary = @"Động";
    } else if (m.fromDynamicResolver) {
        m.resolvedSourceSummary = @"Động (Một phần)";
    } else {
        m.resolvedSourceSummary = @"Baseline";
    }

    BOOL didImprove = ufBaseChanged ||
        (m.fromDynamicResolver && !before.fromDynamicResolver) ||
        (m.completeDynamic && !before.completeDynamic) ||
        (m.hasCoreTypeDefs && !before.hasCoreTypeDefs) ||
        (m.hasMatchCollections && !before.hasMatchCollections) ||
        (m.hasVerifiedTypeInfos && !before.hasVerifiedTypeInfos) ||
        (m.hasGunFeelTunings && !before.hasGunFeelTunings) ||
        (m.hasFullCombatTunings && !before.hasFullCombatTunings) ||
        (m.matchPlayerDictCount > before.matchPlayerDictCount) ||
        (m.matchPlayerListCount > before.matchPlayerListCount) ||
        (m.matchPlayerHashSetCount > before.matchPlayerHashSetCount) ||
        (m.weaponSubStatFloatCount > before.weaponSubStatFloatCount) ||
        (m.weaponSubStatScatterCount > before.weaponSubStatScatterCount) ||
        (m.attrFireIntervalCount > before.attrFireIntervalCount) ||
        (m.attrScatterCount > before.attrScatterCount) ||
        (m.attrScatterObjCount > before.attrScatterObjCount) ||
        (m.attrRecoilCount > before.attrRecoilCount) ||
        (m.weaponFireIntervalCount > before.weaponFireIntervalCount) ||
        (m.weaponScatterCount > before.weaponScatterCount) ||
        (m.weaponRecoilCount > before.weaponRecoilCount) ||
        (m.gunFeelRecoilCount > before.gunFeelRecoilCount) ||
        (m.gunFeelScatterCount > before.gunFeelScatterCount) ||
        (m.weaponTypeInfoRVA != 0 && before.weaponTypeInfoRVA == 0) ||
        (m.odcgFloatOffset != 0 && before.odcgFloatOffset == 0) ||
        (m.attrIsAmmoFreeOffset != 0 && before.attrIsAmmoFreeOffset == 0) ||
        (m.weaponCurAmmoOffset != 0 && before.weaponCurAmmoOffset == 0) ||
        (m.attrReloadScaleOffset != 0 && before.attrReloadScaleOffset == 0) ||
        (m.reloadScaleIsFdiv != 0 && before.reloadScaleIsFdiv == 0) ||
        (m.gameVarDefTiRVA != 0 && before.gameVarDefTiRVA == 0) ||
        (fabsf(m.gameVarFireIntervalLowerBound - before.gameVarFireIntervalLowerBound) > 0.001f) ||
        (fabsf(m.gameVarTakeDmgFireIntervalCheck - before.gameVarTakeDmgFireIntervalCheck) > 0.001f) ||
        (m.weaponScatterVtableOffset != 0 && before.weaponScatterVtableOffset == 0) ||
        (m.weaponOrigScatterFn != 0 && before.weaponOrigScatterFn == 0) ||
        (m.weaponScatterKglVtableOffset != 0 && before.weaponScatterKglVtableOffset == 0) ||
        (m.weaponOrigScatterKglFn != 0 && before.weaponOrigScatterKglFn == 0) ||
        (m.weaponScatterLoejVtableOffset != 0 && before.weaponScatterLoejVtableOffset == 0) ||
        (m.weaponOrigScatterLoejFn != 0 && before.weaponOrigScatterLoejFn == 0) ||
        (m.weaponOrigAimFn != 0 && before.weaponOrigAimFn == 0) ||
        (m.silentGadgetFn != 0 && before.silentGadgetFn == 0) ||
        (m.silentGadgetMode != 0 && before.silentGadgetMode == 0) ||
        (m.zeroFloatGadgetFn != 0 && before.zeroFloatGadgetFn == 0) ||
        (m.voidRetGadgetFn != 0 && before.voidRetGadgetFn == 0) ||
        (m.mmekOrigScatterFn1 != 0 && before.mmekOrigScatterFn1 == 0) ||
        (m.baseGameTypeInfoRVA != before.baseGameTypeInfoRVA) ||
        (m.playerTypeInfoRVA != before.playerTypeInfoRVA) ||
        (m.matchGameTypeInfoRVA != before.matchGameTypeInfoRVA);

    *dst = m;
    return didImprove;
}

static FFHUDSettings AstraToFFSettings(AstraHUDConfig c) {
    BOOL aimOn = (BOOL)c.aimEnabled;
    BOOL silentOn = (BOOL)(c.silentAimEnabled && !aimOn);
    FFHUDSettings s = {
        .espEnabled = (BOOL)c.espEnabled,
        .showBots = (BOOL)c.showBots,
        .showLine = (BOOL)c.showLine,
        .showBox = (BOOL)c.showBox,
        .showHP = (BOOL)c.showHP,
        .showName = (BOOL)c.showName,
        .showDistance = (BOOL)c.showDistance,
        .showSkeleton = (BOOL)c.showSkeleton,
        .espMaxDistance = (c.espMaxDistance >= 50.0f && c.espMaxDistance <= 500.0f) ? c.espMaxDistance : 300.0f,
        .wideCamEnabled = (BOOL)c.wideCamEnabled,
        .wideCamFOV = c.wideCamFOV,
        .aimEnabled = aimOn,
        .silentAimEnabled = silentOn,
        .fastReloadEnabled = (BOOL)c.fastReloadEnabled,
        .noReloadEnabled = (BOOL)c.noReloadEnabled,
        .hideFromCapture = (BOOL)c.hideFromCapture,
        .showAimFov = (BOOL)c.showAimFov,
        .aimIgnoreBots = (BOOL)c.aimIgnoreBots,
        .aimFovRadius = (c.aimFovRadius >= 40.0f && c.aimFovRadius <= 260.0f) ? c.aimFovRadius : 110.0f,
        .aimBone = (c.aimBone >= 0 && c.aimBone <= 2) ? c.aimBone : 0,
        .aimTrigger = (c.aimTrigger >= 0 && c.aimTrigger <= 3) ? c.aimTrigger : 3,
        .randomBoneEnabled = (BOOL)c.randomBoneEnabled,
    };
    return s;
}

static AstraHUDConfig AstraFromFFSettings(FFHUDSettings s) {
    bool aimOn = s.aimEnabled != NO;
    bool silentOn = (s.silentAimEnabled != NO) && !aimOn;
    AstraHUDConfig c = {
        .espEnabled = s.espEnabled != NO,
        .showBots = s.showBots != NO,
        .showLine = s.showLine != NO,
        .showBox = s.showBox != NO,
        .showHP = s.showHP != NO,
        .showName = s.showName != NO,
        .showDistance = s.showDistance != NO,
        .showSkeleton = s.showSkeleton != NO,
        .espMaxDistance = s.espMaxDistance,
        .wideCamEnabled = s.wideCamEnabled != NO,
        .wideCamFOV = s.wideCamFOV,
        .aimEnabled = aimOn,
        .silentAimEnabled = silentOn,
        .fastReloadEnabled = s.fastReloadEnabled != NO,
        .noReloadEnabled = s.noReloadEnabled != NO,
        .hideFromCapture = s.hideFromCapture != NO,
        .showAimFov = s.showAimFov != NO,
        .aimIgnoreBots = s.aimIgnoreBots != NO,
        .aimFovRadius = s.aimFovRadius,
        .aimBone = s.aimBone,
        .aimTrigger = s.aimTrigger,
        .randomBoneEnabled = s.randomBoneEnabled != NO,
    };
    return c;
}

static void AstraEmitLog(NSString *line) {
    if (!line) return;
    AstraLogCallback cb = gOnLog;
    if (cb) {
        dispatch_async(dispatch_get_main_queue(), ^{
            cb(line);
        });
    }
}

static void AstraResetSceneDebug(BOOL resetLogState) {
    atomic_store(&gMatchMissCount, 0);
    atomic_store(&gInMatchEmptyDrawCount, 0);
    atomic_store(&gLastRawPlayers, 0);
    @synchronized(@"AstraSceneDbgLock") {
        gLastSceneDbg[0] = '\0';
        if (resetLogState) {
            gLastLoggedDbg[0] = '\0';
            gLastLoggedInMatch = -1;
        }
    }
}

static void AstraUpdateSceneDebug(const char *reason, int32_t rawPlayers, BOOL inMatchNow) {
    char clean[48];
    clean[0] = '\0';
    if (reason && reason[0] != '\0') {
        strlcpy(clean, reason, sizeof(clean));
    }
    atomic_store(&gLastRawPlayers, rawPlayers);
    BOOL shouldLog = NO;
    @synchronized(@"AstraSceneDbgLock") {
        strlcpy(gLastSceneDbg, clean, sizeof(gLastSceneDbg));
        int matchFlag = inMatchNow ? 1 : 0;
        if (gLastLoggedInMatch != matchFlag || strcmp(gLastLoggedDbg, clean) != 0) {
            gLastLoggedInMatch = matchFlag;
            strlcpy(gLastLoggedDbg, clean, sizeof(gLastLoggedDbg));
            shouldLog = YES;
        }
    }
    if (shouldLog) {
        NSString *rStr = (clean[0] != '\0') ? [NSString stringWithUTF8String:clean] : @"ok";
        AstraEmitLog([NSString stringWithFormat:@"[Match] state=%@ raw=%d reason=%@",
                      inMatchNow ? @"IN_MATCH" : @"LOBBY", (int)rawPlayers, rStr]);
    }
}

static NSString *AstraCopySceneDebugString(void) {
    char buf[48];
    buf[0] = '\0';
    @synchronized(@"AstraSceneDbgLock") {
        strlcpy(buf, gLastSceneDbg, sizeof(buf));
    }
    if (buf[0] == '\0') return nil;
    return [NSString stringWithUTF8String:buf];
}

static void AstraEmitStatus(AstraPhase phase,
                            float progress,
                            NSString *status,
                            BOOL inMatch,
                            int32_t enemies,
                            float liveFOV,
                            NSString *offsetSource) {
    AstraStatusCallback cb = gOnStatus;
    if (cb) {
        dispatch_async(dispatch_get_main_queue(), ^{
            cb(phase, progress, status, inMatch, enemies, liveFOV, offsetSource);
        });
    }
}

#pragma mark - Silent Background Audio Keepalive

static void AstraStartAudioKeepalive(void) {
    if (gAudioEngine && gAudioEngine.isRunning) return;
    NSError *err = nil;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback
             withOptions:AVAudioSessionCategoryOptionMixWithOthers
                   error:&err];
    [session setActive:YES error:&err];

    if (!gAudioEngine) {
        gAudioEngine = [[AVAudioEngine alloc] init];
        gAudioPlayer = [[AVAudioPlayerNode alloc] init];
        [gAudioEngine attachNode:gAudioPlayer];

        AVAudioFormat *fmt = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100.0 channels:1];
        gSilentBuffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:44100];
        gSilentBuffer.frameLength = 44100;
        if (gSilentBuffer.floatChannelData && gSilentBuffer.floatChannelData[0]) {
            memset(gSilentBuffer.floatChannelData[0], 0, 44100 * sizeof(float));
        }
        [gAudioEngine connect:gAudioPlayer to:gAudioEngine.mainMixerNode format:fmt];
        gAudioEngine.mainMixerNode.outputVolume = 0.0f;
    }

    if ([gAudioEngine startAndReturnError:&err]) {
        [gAudioPlayer scheduleBuffer:gSilentBuffer
                              atTime:nil
                             options:AVAudioPlayerNodeBufferLoops
                   completionHandler:nil];
        [gAudioPlayer play];
        AstraEmitLog(@"[Audio] Keepalive nền đang hoạt động (MixWithOthers)");
    } else {
        AstraEmitLog([NSString stringWithFormat:@"[Audio] Keepalive warning: %@", err.localizedDescription ?: @"unknown"]);
    }
}

static void AstraStopAudioKeepalive(void) {
    if (gAudioPlayer) [gAudioPlayer stop];
    if (gAudioEngine) [gAudioEngine stop];
}

#pragma mark - Clean Termination Hooks

static void AstraCleanupAtExit(void) {
    if (krw_is_ready()) {
        krw_deinit();
    }
}

static void AstraInstallLifecycleGuards(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        atexit(AstraCleanupAtExit);
        [[NSNotificationCenter defaultCenter]
            addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
            NSNumber *typeNum = note.userInfo[AVAudioSessionInterruptionTypeKey];
            if (typeNum && typeNum.unsignedIntegerValue == AVAudioSessionInterruptionTypeEnded &&
                atomic_load(&gRunning) && !atomic_load(&gPaused)) {
                dispatch_queue_t q = gWorkQueue ?: dispatch_get_main_queue();
                dispatch_async(q, ^{
                    if (atomic_load(&gRunning) && !atomic_load(&gPaused)) {
                        AstraStartAudioKeepalive();
                    }
                });
            }
        }];

        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationWillTerminateNotification
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *note) {
            AstraHUDShutdown();
        }];

        signal(SIGTERM, SIG_IGN);
        signal(SIGINT, SIG_IGN);
        signal(SIGHUP, SIG_IGN);

        dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
        gSigTermSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, q);
        dispatch_source_set_event_handler(gSigTermSrc, ^{ AstraHUDShutdown(); });
        dispatch_resume(gSigTermSrc);

        gSigIntSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGINT, 0, q);
        dispatch_source_set_event_handler(gSigIntSrc, ^{ AstraHUDShutdown(); });
        dispatch_resume(gSigIntSrc);

        gSigHupSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGHUP, 0, q);
        dispatch_source_set_event_handler(gSigHupSrc, ^{ AstraHUDShutdown(); });
        dispatch_resume(gSigHupSrc);
    });
}

#pragma mark - Frame & Telemetry Tick

static void AstraRunGameTickAsync(void) {
    if (!atomic_load(&gRunning) || atomic_load(&gPaused)) return;

    FFHUDSettings settingsSnap = AstraCopySettingsSnapshot();
    NSInteger effOri = atomic_load(&gEffOrientation);
    CGSize portraitSz = CGSizeMake(atomic_load(&gPortraitW), atomic_load(&gPortraitH));
    CGSize logicalSz = CGSizeMake(atomic_load(&gLogicalW), atomic_load(&gLogicalH));

    // 1. Attach / re-attach via kernel pidhashtbl (throttled ~1.2s when idle -> <0.2% CPU)
    uint64_t nowMs = (uint64_t)([[NSDate date] timeIntervalSince1970] * 1000.0);
    BOOL hasOff = atomic_load(&gHasValidOffsets);
    BOOL inMatchCached = atomic_load(&gLastInMatch);
    BOOL wantLobbyRetry = (gGameProc.pid > 1) && hasOff && !inMatchCached &&
                          (gGameProc.globalMetadataAddr != 0) &&
                          !gHasCompleteDynamicOffsets && (gLobbyMetaAttempts < 10) &&
                          (gLobbyStagnantAttempts < 2) &&
                          ((nowMs - gLastLobbyMetaMs) >= 3000);
    BOOL needAttach = (gGameProc.pid <= 1) || !hasOff || (!gHasMetadataOffsets && gMetaWaitCount < 15) || wantLobbyRetry;
    static uint64_t sLastAttachMs = 0;
    uint64_t attachIntervalMs = (gGameProc.pid <= 1 || (hasOff && !wantLobbyRetry)) ? 1200 : 500;
    if (needAttach && (nowMs - sLastAttachMs) >= attachIntervalMs) {
        sLastAttachMs = nowMs;
        FFTargetProcessInfo candidate = {0};
        NSString *attachErr = nil;
        NSArray<NSString *> *ffNames = @[@"FreeFireVN", @"FreeFire", @"freefireth", @"FreeFireMAX", @"FreeFireTH"];
        if (FFProcMemAttachByNames(ffNames, &candidate, &attachErr)) {
            gLoggedProcMissOnce = NO;
            if (candidate.pid != gResolvedPID) {
                FFSceneResetState();
                FFProcMemInvalidateTarget();
                if (!FFProcMemAttachByNames(ffNames, &candidate, NULL)) return;
                atomic_fetch_add(&gMetaEpoch, 1U);
                pthread_mutex_lock(&gOffsetsLock);
                memset(&gGameOffsets, 0, sizeof(gGameOffsets));
                pthread_mutex_unlock(&gOffsetsLock);
                atomic_store(&gHasValidOffsets, false);
                gHasMetadataOffsets = NO;
                gHasCompleteDynamicOffsets = NO;
                gMetaWaitCount = 0;
                gLobbyMetaAttempts = 0;
                gInMatchMetaAttempts = 0;
                gLobbyStagnantAttempts = 0;
                gInMatchStagnantAttempts = 0;
                gLastLobbyMetaMs = 0;
                gLastInMatchMetaMs = 0;
                gOffsetsPID = -1;
                gOffsetsUFBase = 0;
                gLoggedModErrOnce = NO;
                gResolvedPID = candidate.pid;
                gConfirmedFacadePID = -1;
                gAutoRescanCount = 0;
                gLastRescanMs = 0;
                gLastTlbFlushMs = 0;
                gFacadeZeroCount = 0;
                AstraEmitLog([NSString stringWithFormat:@"[Game] Phát hiện Free Fire PID %d", (int)candidate.pid]);
            }
            NSString *modErr = nil;
            if (FFProcMemLocateGameModules(&candidate, &modErr)) {
                gGameProc = candidate;
                atomic_store(&gGameAttached, true);
                BOOL hasMeta = (candidate.globalMetadataAddr != 0);
                BOOL uuidChanged = !candidate.hasUUID || memcmp(gResolvedUUID, candidate.unityFrameworkUUID, 16) != 0;
                BOOL upgradedMeta = (!gHasMetadataOffsets && hasMeta);
                BOOL retryLobbyMeta = (!inMatchCached && hasMeta && !gHasCompleteDynamicOffsets &&
                                       gLobbyMetaAttempts < 10 && (nowMs - gLastLobbyMetaMs) >= 3000);
                if (!atomic_load(&gHasValidOffsets) || uuidChanged || upgradedMeta || retryLobbyMeta) {
                    BOOL canRunAsyncMeta = (atomic_load(&gHasValidOffsets) && !uuidChanged && gMetaQueue != NULL);
                    if (canRunAsyncMeta) {
                        if (!atomic_exchange(&gMetaProbeBusy, true)) {
                            AstraEmitLog([NSString stringWithFormat:@"[Game] Modules: UF=%#llx meta=%#llx",
                                          candidate.unityFrameworkBase, candidate.globalMetadataAddr]);
                            if (candidate.hasUUID) memcpy(gResolvedUUID, candidate.unityFrameworkUUID, 16);
                            if (hasMeta) {
                                gLobbyMetaAttempts++;
                                gLastLobbyMetaMs = nowMs;
                            }
                            uint32_t epochSnap = atomic_load(&gMetaEpoch);
                            FFTargetProcessInfo pWork = gGameProc;
                            dispatch_async(gMetaQueue, ^{
                                if (atomic_load(&gMetaEpoch) == epochSnap && !atomic_load(&gLocalFiringNow)) {
                                    NSString *offErr = nil;
                                    FFGameOffsets nextOff;
                                    FFPopulateBaselineOffsets(&nextOff);
                                    if (FFResolveDynamicOffsets(&pWork, &nextOff, ^(NSString *line) {
                                        AstraEmitLog(line);
                                    }, &offErr) && nextOff.valid && atomic_load(&gMetaEpoch) == epochSnap) {
                                        pthread_mutex_lock(&gOffsetsLock);
                                        BOOL samePidValid = (gOffsetsPID == pWork.pid && gGameOffsets.valid);
                                        BOOL ufBaseChanged = (samePidValid && gOffsetsUFBase != 0 &&
                                                              gOffsetsUFBase != pWork.unityFrameworkBase);
                                        BOOL didImprove = YES;
                                        if (samePidValid) {
                                            didImprove = AstraMergeResolvedOffsets(&gGameOffsets, &nextOff, ufBaseChanged);
                                            gLobbyStagnantAttempts = didImprove ? 0 : (gLobbyStagnantAttempts + 1);
                                        } else {
                                            gGameOffsets = nextOff;
                                            gLobbyStagnantAttempts = 0;
                                        }
                                        gOffsetsPID = pWork.pid;
                                        gOffsetsUFBase = pWork.unityFrameworkBase;
                                        FFGameOffsets snapOff = gGameOffsets;
                                        pthread_mutex_unlock(&gOffsetsLock);
                                        atomic_store(&gHasValidOffsets, true);
                                        gHasMetadataOffsets = snapOff.fromDynamicResolver ? YES : NO;
                                        gHasCompleteDynamicOffsets = snapOff.completeDynamic ? YES : NO;
                                        if (!gHasMetadataOffsets) gMetaWaitCount++;
                                        if (hasMeta) {
                                            gLastLobbyMetaMs = (uint64_t)([[NSDate date] timeIntervalSince1970] * 1000.0);
                                        }
                                        if (!samePidValid || didImprove) {
                                            AstraEmitLog([NSString stringWithFormat:@"[Offsets] Sẵn sàng (%@)",
                                                          snapOff.resolvedSourceSummary ?: (snapOff.fromDynamicResolver ? @"Động" : @"Baseline")]);
                                        }
                                    } else if (hasMeta) {
                                        gLastLobbyMetaMs = (uint64_t)([[NSDate date] timeIntervalSince1970] * 1000.0);
                                    }
                                }
                                atomic_store(&gMetaProbeBusy, false);
                            });
                        }
                    } else {
                        AstraEmitLog([NSString stringWithFormat:@"[Game] Modules: UF=%#llx meta=%#llx",
                                      candidate.unityFrameworkBase, candidate.globalMetadataAddr]);
                        if (candidate.hasUUID) memcpy(gResolvedUUID, candidate.unityFrameworkUUID, 16);
                        if (hasMeta) {
                            gLobbyMetaAttempts++;
                            gLastLobbyMetaMs = nowMs;
                        }
                        NSString *offErr = nil;
                        FFGameOffsets nextOff;
                        FFPopulateBaselineOffsets(&nextOff);
                        if (FFResolveDynamicOffsets(&gGameProc, &nextOff, ^(NSString *line) {
                            AstraEmitLog(line);
                        }, &offErr)) {
                            pthread_mutex_lock(&gOffsetsLock);
                            BOOL samePidValid = (gOffsetsPID == gGameProc.pid && gGameOffsets.valid && !uuidChanged);
                            BOOL ufBaseChanged = (samePidValid && gOffsetsUFBase != 0 &&
                                                  gOffsetsUFBase != gGameProc.unityFrameworkBase);
                            BOOL didImprove = YES;
                            if (samePidValid) {
                                didImprove = AstraMergeResolvedOffsets(&gGameOffsets, &nextOff, ufBaseChanged);
                                gLobbyStagnantAttempts = didImprove ? 0 : (gLobbyStagnantAttempts + 1);
                            } else {
                                gGameOffsets = nextOff;
                                gLobbyStagnantAttempts = 0;
                            }
                            gOffsetsPID = gGameProc.pid;
                            gOffsetsUFBase = gGameProc.unityFrameworkBase;
                            FFGameOffsets snapOff = gGameOffsets;
                            pthread_mutex_unlock(&gOffsetsLock);
                            atomic_store(&gHasValidOffsets, true);
                            gHasMetadataOffsets = snapOff.fromDynamicResolver ? YES : NO;
                            gHasCompleteDynamicOffsets = snapOff.completeDynamic ? YES : NO;
                            if (!gHasMetadataOffsets) gMetaWaitCount++;
                            if (hasMeta) {
                                gLastLobbyMetaMs = (uint64_t)([[NSDate date] timeIntervalSince1970] * 1000.0);
                            }
                            if (!samePidValid || didImprove) {
                                AstraEmitLog([NSString stringWithFormat:@"[Offsets] Sẵn sàng (%@)",
                                              snapOff.resolvedSourceSummary ?: (snapOff.fromDynamicResolver ? @"Động" : @"Baseline")]);
                            }
                        } else {
                            if (hasMeta) {
                                gLastLobbyMetaMs = (uint64_t)([[NSDate date] timeIntervalSince1970] * 1000.0);
                            }
                            if (gOffsetsPID == gGameProc.pid && gGameOffsets.valid && !uuidChanged) {
                                // Keep existing merged/baseline offsets (e.g. gf(12/12)) intact across partial retries
                                atomic_store(&gHasValidOffsets, true);
                                if (offErr.length > 0) {
                                    AstraEmitLog([NSString stringWithFormat:@"[Offsets] Retry giữ cache cũ (%@)", offErr]);
                                }
                            } else {
                                FFProcMemResetModules();
                                gGameProc.unityFrameworkBase = 0;
                                gGameProc.globalMetadataAddr = 0;
                                atomic_store(&gHasValidOffsets, false);
                                gHasMetadataOffsets = NO;
                                gMetaWaitCount = 0;
                                if (offErr.length > 0) {
                                    AstraEmitLog([NSString stringWithFormat:@"[Offsets] Lỗi (%@) -> quét lại UnityFramework...", offErr]);
                                }
                            }
                        }
                    }
                }
            } else {
                gGameProc = candidate;
                atomic_store(&gGameAttached, true);
                if (!gLoggedModErrOnce && modErr.length > 0) {
                    gLoggedModErrOnce = YES;
                    AstraEmitLog([NSString stringWithFormat:@"[Game] LocateModules: %@", modErr]);
                }
            }
        } else {
            if (!gLoggedProcMissOnce && attachErr.length > 0) {
                gLoggedProcMissOnce = YES;
                AstraEmitLog([NSString stringWithFormat:@"[Game] Chưa thấy FreeFire: %@", attachErr]);
            }
            if (gGameProc.pid > 1) {
                AstraEmitLog(@"[Game] Free Fire VN đã thoát — chờ mở lại...");
            }
            FFSceneResetState();
            atomic_fetch_add(&gMetaEpoch, 1U);
            pthread_mutex_lock(&gOffsetsLock);
            memset(&gGameOffsets, 0, sizeof(gGameOffsets));
            pthread_mutex_unlock(&gOffsetsLock);
            memset(&gGameProc, 0, sizeof(gGameProc));
            atomic_store(&gGameAttached, false);
            atomic_store(&gHasValidOffsets, false);
            gHasMetadataOffsets = NO;
            gHasCompleteDynamicOffsets = NO;
            gMetaWaitCount = 0;
            gLobbyMetaAttempts = 0;
            gInMatchMetaAttempts = 0;
            gLobbyStagnantAttempts = 0;
            gInMatchStagnantAttempts = 0;
            gLastLobbyMetaMs = 0;
            gLastInMatchMetaMs = 0;
            gOffsetsPID = -1;
            gOffsetsUFBase = 0;
            gLoggedModErrOnce = NO;
            gResolvedPID = -1;
            gDidAutoDumpPID = -1;
            gConfirmedFacadePID = -1;
            gAutoRescanCount = 0;
            gLastRescanMs = 0;
            gLastTlbFlushMs = 0;
            gFacadeZeroCount = 0;
            atomic_store(&gDidAutoDumpMatch, false);
            atomic_store(&gDidAutoDumpZeroEnemies, false);
            atomic_store(&gLastInMatch, false);
            atomic_store(&gLastEnemies, 0);
            AstraResetSceneDebug(YES);
        }
    }

    // Never force periodic global TLB flushes during steady gameplay or while firing;
    // `FFProcMem` handles transient misses automatically without wiping 2048 cached PTEs.
    (void)gLastTlbFlushMs;

    // 2. Read scene & update overlay if attached and modules resolved
    static uint64_t sMatchEnterMs = 0;
    static BOOL sHadFrameWork = NO;
    BOOL didDraw = NO;
    FFGameOffsets offSnap = {0};
    pthread_mutex_lock(&gOffsetsLock);
    offSnap = gGameOffsets;
    pthread_mutex_unlock(&gOffsetsLock);
    FFTargetProcessInfo procSnap = gGameProc;

    BOOL wantFrameWork = (settingsSnap.espEnabled || settingsSnap.wideCamEnabled ||
                          settingsSnap.aimEnabled || settingsSnap.silentAimEnabled ||
                          settingsSnap.fastReloadEnabled || settingsSnap.noReloadEnabled);
    if (!wantFrameWork && sHadFrameWork && procSnap.pid > 1 && atomic_load(&gHasValidOffsets)) {
        FFSceneSnapshot cleanupScene = {0};
        FFSceneReadFrame(&procSnap, &offSnap, &settingsSnap, logicalSz, &cleanupScene);
        sHadFrameWork = NO;
    }
    if (procSnap.pid > 1 && atomic_load(&gHasValidOffsets) && wantFrameWork) {
        sHadFrameWork = YES;
        FFSceneSnapshot scene = {0};
        if (FFSceneReadFrame(&procSnap, &offSnap, &settingsSnap, logicalSz, &scene) && scene.inMatch) {
            atomic_store(&gLocalFiringNow, scene.localFiring ? true : false);
            gFacadeZeroCount = 0;
            gConfirmedFacadePID = procSnap.pid;
            atomic_store(&gMatchMissCount, 0);
            atomic_store(&gLastInMatch, true);
            atomic_store(&gLastEnemies, scene.totalEnemyCount);
            if (scene.currentFOV > 10.0f) atomic_store(&gLastFOV, scene.currentFOV);
            AstraUpdateSceneDebug(scene.debugReason, scene.rawPlayerCount, YES);
            if (!atomic_exchange(&gDidAutoDumpMatch, true)) {
                sMatchEnterMs = nowMs;
                AstraEmitLog([NSString stringWithFormat:@"[Match] Đã vào trận (PID %d, UF=%#llx, raw=%d)",
                              (int)procSnap.pid, (unsigned long long)procSnap.unityFrameworkBase, (int)scene.rawPlayerCount]);
            }
            if (settingsSnap.silentAimEnabled && !settingsSnap.aimEnabled &&
                offSnap.silentGadgetFn == 0 &&
                (offSnap.playerLastAimInfoOffset == 0 || offSnap.aimInfoPointOffset == 0)) {
                static pid_t sLoggedSilentMissPID = -1;
                if (sLoggedSilentMissPID != procSnap.pid) {
                    sLoggedSilentMissPID = procSnap.pid;
                    AstraEmitLog(@"[Silent] Chưa tìm được offset AimInfo đạn đuổi — đang tiếp tục dò nền...");
                }
            }

            // Dispatch metadata & combat probing asynchronously on low-priority gMetaQueue so 60Hz gGameQueue NEVER stalls
            static pid_t sLastCombatPID = 0;
            static uint64_t sLastCombatProbeMs = 0;
            static int sCombatProbeAttempts = 0;
            static BOOL sPrevProbeInMatch = NO;
            if (sLastCombatPID != procSnap.pid) {
                sLastCombatPID = procSnap.pid;
                sLastCombatProbeMs = 0;
                sCombatProbeAttempts = 0;
                sPrevProbeInMatch = NO;
            }
            if (!sPrevProbeInMatch && scene.inMatch) {
                sCombatProbeAttempts = 0;
            }
            sPrevProbeInMatch = scene.inMatch;

            BOOL matchGracePassed = (sMatchEnterMs == 0 || (nowMs - sMatchEnterMs) >= 2500ULL);
            BOOL wantInMatchUpgrade = (matchGracePassed &&
                                       !gHasCompleteDynamicOffsets &&
                                       gInMatchMetaAttempts < 6 &&
                                       gInMatchStagnantAttempts < 2 &&
                                       (nowMs - gLastInMatchMetaMs) >= 3500ULL);
            uint64_t retryIntervalMs = (sCombatProbeAttempts < 3) ? 4000ULL : ((sCombatProbeAttempts < 14) ? 7500ULL : 12000ULL);
            BOOL missingSilentGadget = (offSnap.silentGadgetFn == 0 || offSnap.silentGadgetMode == 0);
            BOOL needGadgetRetry = (missingSilentGadget &&
                                    (sCombatProbeAttempts < 14 || settingsSnap.silentAimEnabled));
            BOOL wantCombatProbe = (matchGracePassed &&
                                    (missingSilentGadget ||
                                     offSnap.weaponOrigAimFn == 0 ||
                                     !offSnap.hasMatchCollections ||
                                     offSnap.attrShootNoReloadOffset == 0 ||
                                     offSnap.attrReloadScaleOffset == 0 ||
                                     (offSnap.reloadScaleIsFdiv == 0 && sCombatProbeAttempts < 2)) &&
                                    ((sCombatProbeAttempts < 6) || needGadgetRetry) &&
                                    (nowMs - sLastCombatProbeMs >= retryIntervalMs));

            if ((wantInMatchUpgrade || wantCombatProbe) && !scene.localFiring && !atomic_load(&gLocalFiringNow) && gMetaQueue) {
                if (!atomic_exchange(&gMetaProbeBusy, true)) {
                    uint32_t epochSnap = atomic_load(&gMetaEpoch);
                    FFTargetProcessInfo metaProc = procSnap;
                    __block FFGameOffsets metaOff = offSnap;
                    BOOL doUpgrade = wantInMatchUpgrade;
                    BOOL doCombat = wantCombatProbe;
                    if (doUpgrade) {
                        gInMatchMetaAttempts++;
                        gLastInMatchMetaMs = nowMs;
                    }
                    if (doCombat) {
                        sCombatProbeAttempts++;
                        sLastCombatProbeMs = nowMs;
                    }
                    dispatch_async(gMetaQueue, ^{
                        FFTargetProcessInfo pWork = metaProc;
                        if (doUpgrade && atomic_load(&gMetaEpoch) == epochSnap && !atomic_load(&gLocalFiringNow)) {
                            if (pWork.globalMetadataAddr == 0) {
                                FFTargetProcessInfo refreshed = pWork;
                                if (FFProcMemLocateGameModules(&refreshed, NULL) && refreshed.globalMetadataAddr) {
                                    pWork = refreshed;
                                    pthread_mutex_lock(&gOffsetsLock);
                                    if (atomic_load(&gMetaEpoch) == epochSnap && gGameProc.pid == refreshed.pid) {
                                        gGameProc = refreshed;
                                    }
                                    pthread_mutex_unlock(&gOffsetsLock);
                                }
                            }
                            if (pWork.globalMetadataAddr) {
                                FFGameOffsets nextOff;
                                FFPopulateBaselineOffsets(&nextOff);
                                if (FFResolveDynamicOffsets(&pWork, &nextOff, ^(NSString *line) {
                                    AstraEmitLog(line);
                                }, NULL) && nextOff.valid && atomic_load(&gMetaEpoch) == epochSnap) {
                                    pthread_mutex_lock(&gOffsetsLock);
                                    BOOL wasComplete = gHasCompleteDynamicOffsets;
                                    BOOL didImprove = AstraMergeResolvedOffsets(&gGameOffsets, &nextOff, NO);
                                    metaOff = gGameOffsets;
                                    pthread_mutex_unlock(&gOffsetsLock);
                                    gInMatchStagnantAttempts = didImprove ? 0 : (gInMatchStagnantAttempts + 1);
                                    gHasMetadataOffsets = (gHasMetadataOffsets || metaOff.fromDynamicResolver) ? YES : NO;
                                    gHasCompleteDynamicOffsets = metaOff.completeDynamic ? YES : NO;
                                    if (didImprove && (gHasCompleteDynamicOffsets || !wasComplete)) {
                                        AstraEmitLog([NSString stringWithFormat:@"[Offsets] Nâng cấp trong trận (%@)",
                                                      metaOff.resolvedSourceSummary ?: @"Động"]);
                                    }
                                } else {
                                    gInMatchStagnantAttempts++;
                                }
                                gLastInMatchMetaMs = (uint64_t)([[NSDate date] timeIntervalSince1970] * 1000.0);
                            }
                        }
                        if (doCombat && atomic_load(&gMetaEpoch) == epochSnap && !atomic_load(&gLocalFiringNow)) {
                            FFGameOffsets probedOff = metaOff;
                            FFProbeResidentCombatMethods(&pWork, &probedOff, ^(NSString *line) {
                                AstraEmitLog(line);
                            });
                            if (atomic_load(&gMetaEpoch) == epochSnap) {
                                pthread_mutex_lock(&gOffsetsLock);
                                (void)AstraMergeResolvedOffsets(&gGameOffsets, &probedOff, NO);
                                if (gGameOffsets.completeDynamic) gHasCompleteDynamicOffsets = YES;
                                pthread_mutex_unlock(&gOffsetsLock);
                            }
                            sLastCombatProbeMs = (uint64_t)([[NSDate date] timeIntervalSince1970] * 1000.0);
                        }
                        atomic_store(&gMetaProbeBusy, false);
                    });
                }
            }
            if (strcmp(scene.debugReason, "nocam") == 0) {
                FFProcMemFlushTLB();
            }

            BOOL needOverlayDraw = (settingsSnap.espEnabled ||
                                    ((settingsSnap.aimEnabled || settingsSnap.silentAimEnabled) && settingsSnap.showAimFov));
            if (needOverlayDraw) {
                HUDVectorFrame vecFrame;
                HUDBuildVectorFrame(&scene, &settingsSnap, portraitSz, gCachedScreenScale, effOri, &vecFrame);
                if (vecFrame.hasDrawable) {
                    SBOverlayPushVectorFrame(&vecFrame);
                    atomic_store(&gLastFrameBlank, false);
                    atomic_store(&gInMatchEmptyDrawCount, 0);
                    didDraw = YES;
                    static BOOL sLoggedFirstDraw = NO;
                    if (!sLoggedFirstDraw && scene.totalEnemyCount > 0) {
                        sLoggedFirstDraw = YES;
                        AstraEmitLog([NSString stringWithFormat:@"[Draw] Vector GPU %.0fx: enemies=%d skel=%d ori=%ld",
                                      (double)gCachedScreenScale, (int)vecFrame.enemyCount, (int)vecFrame.skelSegCount, (long)effOri]);
                        AstraEmitLog(SBOverlayReadbackDiagnostics());
                    }
                }
            }
            if (settingsSnap.silentAimEnabled && !settingsSnap.aimEnabled && scene.silentAimLocked) {
                FFSilentAimPostRenderPulse(&offSnap, settingsSnap.silentAimEnabled, settingsSnap.aimEnabled);
            }
            if (!needOverlayDraw) {
                atomic_store(&gInMatchEmptyDrawCount, 1000);
            } else if (!didDraw) {
                int32_t emptyCnt = atomic_load(&gInMatchEmptyDrawCount);
                if (emptyCnt < 1000) atomic_store(&gInMatchEmptyDrawCount, emptyCnt + 1);
            }
            if (scene.aimLocked && settingsSnap.aimEnabled) {
                static pid_t sLoggedAimPID = -1;
                if (sLoggedAimPID != procSnap.pid) {
                    sLoggedAimPID = procSnap.pid;
                    AstraEmitLog([NSString stringWithFormat:@"[Aim] Đã khóa mục tiêu camera (bone=%d, mode=%d)",
                                  (int)settingsSnap.aimBone, (int)settingsSnap.aimTrigger]);
                }
            } else if (scene.silentAimLocked && settingsSnap.silentAimEnabled && !settingsSnap.aimEnabled) {
                static pid_t sLoggedSilentPID = -1;
                static uint8_t sLoggedSilentMode = 255;
                static BOOL sLoggedSilentVt = NO;
                char vtDiag[96] = {0};
                BOOL vtOn = FFGetSilentVtableStatus(vtDiag, sizeof(vtDiag));
                if (sLoggedSilentPID != procSnap.pid || sLoggedSilentMode != offSnap.silentGadgetMode ||
                    sLoggedSilentVt != vtOn) {
                    sLoggedSilentPID = procSnap.pid;
                    sLoggedSilentMode = offSnap.silentGadgetMode;
                    sLoggedSilentVt = vtOn;
                    AstraEmitLog([NSString stringWithFormat:@"[Silent] Bẻ đạn không rung tâm đã kích hoạt (bone=%d, mode=%d, vt=%d:%s, bt=%d)",
                                  (int)settingsSnap.aimBone, (int)offSnap.silentGadgetMode,
                                  vtOn ? 1 : 0, vtDiag,
                                  (offSnap.playerLastAimInfoOffset && offSnap.aimInfoPointOffset) ? 1 : 0]);
                }
            }
            if (scene.featureLog[0] &&
                (settingsSnap.fastReloadEnabled || settingsSnap.noReloadEnabled)) {
                static char sLastFeatLog[192] = {0};
                if (strcmp(sLastFeatLog, scene.featureLog) != 0) {
                    strlcpy(sLastFeatLog, scene.featureLog, sizeof(sLastFeatLog));
                    AstraEmitLog([NSString stringWithFormat:@"[Tune] %s", scene.featureLog]);
                }
            }
        } else {
            atomic_store(&gLocalFiringNow, false);
            if (strcmp(scene.debugReason, "nocam") == 0 ||
                strncmp(scene.debugReason, "bad", 3) == 0) {
                FFProcMemFlushTLB();
            }
            int32_t misses = atomic_load(&gMatchMissCount);
            if (misses < 1000) {
                misses++;
                atomic_store(&gMatchMissCount, misses);
            }
            if (misses >= 6) {
                atomic_store(&gLastInMatch, false);
                atomic_store(&gLastEnemies, 0);
            }
            if (scene.currentFOV > 10.0f) atomic_store(&gLastFOV, scene.currentFOV);
            AstraUpdateSceneDebug(scene.debugReason, scene.rawPlayerCount,
                                  atomic_load(&gLastInMatch) ? YES : NO);

            BOOL facadeLiveConfirmed =
                (strncmp(scene.debugReason, "facade=0", 8) != 0 &&
                 strncmp(scene.debugReason, "facade_", 7) != 0);
            if (facadeLiveConfirmed) {
                gConfirmedFacadePID = gGameProc.pid;
            }

            // Never wipe verified modules or spam AUTO #1 when sf=0 / sf_comp / sf_nr (e.g. background compressed or lobby init).
            if (strncmp(scene.debugReason, "facade=0", 8) == 0 &&
                gConfirmedFacadePID != gGameProc.pid) {
                gFacadeZeroCount++;
                if (gFacadeZeroCount >= 40 &&
                    gAutoRescanCount < 2 &&
                    (gLastRescanMs == 0 || (nowMs - gLastRescanMs) >= 15000)) {
                    gFacadeZeroCount = 0;
                    gAutoRescanCount++;
                    gLastRescanMs = nowMs;
                    FFProcMemResetModules();
                    gGameProc.unityFrameworkBase = 0;
                    gGameProc.globalMetadataAddr = 0;
                    atomic_store(&gHasValidOffsets, false);
                    gHasMetadataOffsets = NO;
                    gLobbyMetaAttempts = 0;
                    gLastLobbyMetaMs = 0;
                    gMetaWaitCount = 0;
                    AstraEmitLog([NSString stringWithFormat:@"[Game] facade=0 trước init (lần %d/2) -> quét lại UnityFramework...",
                                  gAutoRescanCount]);
                }
            } else {
                gFacadeZeroCount = 0;
            }

            if ((nowMs - sLastAttachMs) >= 1200) {
                sLastAttachMs = nowMs;
                FFTargetProcessInfo verify = {0};
                if (!FFProcMemAttachByNames(@[@"FreeFireVN", @"FreeFire", @"freefireth", @"FreeFireMAX", @"FreeFireTH"], &verify, NULL) ||
                    verify.pid != gGameProc.pid) {
                    FFSceneResetState();
                    atomic_fetch_add(&gMetaEpoch, 1U);
                    pthread_mutex_lock(&gOffsetsLock);
                    memset(&gGameOffsets, 0, sizeof(gGameOffsets));
                    pthread_mutex_unlock(&gOffsetsLock);
                    memset(&gGameProc, 0, sizeof(gGameProc));
                    atomic_store(&gGameAttached, false);
                    atomic_store(&gHasValidOffsets, false);
                    atomic_store(&gLastInMatch, false);
                    atomic_store(&gLastEnemies, 0);
                    AstraResetSceneDebug(YES);
                    gHasMetadataOffsets = NO;
                    gHasCompleteDynamicOffsets = NO;
                    gMetaWaitCount = 0;
                    gLobbyMetaAttempts = 0;
                    gInMatchMetaAttempts = 0;
                    gLastLobbyMetaMs = 0;
                    gLastInMatchMetaMs = 0;
                    gOffsetsPID = -1;
                    gOffsetsUFBase = 0;
                    gResolvedPID = -1;
                    gDidAutoDumpPID = -1;
                    gConfirmedFacadePID = -1;
                    gAutoRescanCount = 0;
                    gLastRescanMs = 0;
                    gLastTlbFlushMs = 0;
                    gFacadeZeroCount = 0;
                    atomic_store(&gDidAutoDumpMatch, false);
                    atomic_store(&gDidAutoDumpZeroEnemies, false);
                }
            }
        }
    } else {
        atomic_store(&gLocalFiringNow, false);
        atomic_store(&gLastInMatch, false);
        atomic_store(&gLastEnemies, 0);
        AstraResetSceneDebug(NO);
    }

    if (!didDraw && atomic_load(&gTestOverlayActive) && !atomic_load(&gPaused)) {
        // SpringBoard native `testBanner` is shown directly by SBOverlaySetTestOverlay(YES)
        didDraw = YES;
    }

    BOOL needOverlayDrawNow = (settingsSnap.espEnabled ||
                               ((settingsSnap.aimEnabled || settingsSnap.silentAimEnabled) && settingsSnap.showAimFov));
    BOOL holdInMatchFrame = (atomic_load(&gLastInMatch) &&
                             atomic_load(&gMatchMissCount) < 6 &&
                             needOverlayDrawNow &&
                             atomic_load(&gInMatchEmptyDrawCount) < 6);
    BOOL shouldBlank = (!didDraw) && !atomic_load(&gTestOverlayActive) && !holdInMatchFrame;
    if (shouldBlank && !atomic_exchange(&gLastFrameBlank, true)) {
        SBOverlayClearVectorFrame();
    }

    // 3. Periodically update SwiftUI status card (~every 500ms)
    static uint64_t sLastStatusMs = 0;
    if ((nowMs - sLastStatusMs) >= 500) {
        sLastStatusMs = nowMs;
        BOOL inMatch = atomic_load(&gLastInMatch);
        int32_t enemies = atomic_load(&gLastEnemies);
        float fov = atomic_load(&gLastFOV);
        BOOL offOK = atomic_load(&gHasValidOffsets);
        NSString *statusMsg = nil;
        pthread_mutex_lock(&gOffsetsLock);
        pid_t statusPID = gGameProc.pid;
        NSString *offSummary = gGameOffsets.resolvedSourceSummary;
        BOOL offFromDyn = gGameOffsets.fromDynamicResolver;
        pthread_mutex_unlock(&gOffsetsLock);
        if (statusPID <= 1) {
            statusMsg = @"ESP Overlay đã bật • Hãy mở Free Fire VN";
        } else if (!offOK) {
            statusMsg = [NSString stringWithFormat:@"Đã gắn PID %d • Đang giải mã metadata...", (int)statusPID];
        } else if (inMatch) {
            statusMsg = [NSString stringWithFormat:@"Trong trận (PID %d) • %d mục tiêu", (int)statusPID, (int)enemies];
        } else {
            statusMsg = [NSString stringWithFormat:@"Đã gắn PID %d • Sẵn sàng ngoài sảnh", (int)statusPID];
        }
        NSString *offMode = offOK
            ? (offSummary ?: (offFromDyn ? @"Động" : @"Baseline"))
            : @"Chưa dò";
        AstraEmitStatus(AstraPhaseRunning, 1.0f, statusMsg, inMatch, enemies, fov, offMode);
    }
}

static void AstraProcessOneTick(void) {
    if (!atomic_load(&gRunning)) return;
    gLoopCounter++;

    BOOL attached = atomic_load(&gGameAttached);
    BOOL inMatch  = atomic_load(&gLastInMatch);
    int32_t enemies = atomic_load(&gLastEnemies);
    BOOL interacting = SBOverlayIsInteracting();

    // Poll SpringBoard orientation at ~10 Hz (every 12 ticks at 120Hz) or immediately on interaction to avoid IPC stalls
    if (interacting || gLoopCounter <= 2 || (gLoopCounter % 12) == 0) {
        SBLiveHUDState sbState = {0};
        NSString *sbStatusLine = nil;
        if (attached) {
            if (!atomic_load(&gHasValidOffsets)) {
                sbStatusLine = @"Đang dò offset động...";
            } else if (!inMatch) {
                NSString *dbg = AstraCopySceneDebugString();
                if (dbg.length > 0) {
                    sbStatusLine = [NSString stringWithFormat:@"Đã gắn FF VN • %@", dbg];
                } else {
                    sbStatusLine = @"Đã gắn Free Fire VN • Sảnh chờ";
                }
            }
        } else {
            sbStatusLine = @"Chờ mở Free Fire VN...";
        }

        FFHUDSettings prevSettings = AstraCopySettingsSnapshot();
        FFHUDSettings settingsCopy = prevSettings;
        SBOverlayPollAndSync(&settingsCopy, attached, inMatch, enemies, sbStatusLine, &sbState);

        atomic_store(&gEffOrientation, sbState.effectiveOrientation);
        atomic_store(&gPortraitW, sbState.portraitBounds.width);
        atomic_store(&gPortraitH, sbState.portraitBounds.height);
        atomic_store(&gLogicalW, sbState.logicalScreenSize.width);
        atomic_store(&gLogicalH, sbState.logicalScreenSize.height);

        if (sbState.settingsChanged || sbState.sliderFOVChanged) {
            if (!prevSettings.silentAimEnabled && settingsCopy.silentAimEnabled) {
                settingsCopy.aimEnabled = NO;
            } else {
                settingsCopy.silentAimEnabled = (BOOL)(settingsCopy.silentAimEnabled && !settingsCopy.aimEnabled);
            }
            AstraStoreSettings(settingsCopy);
            if (gOnConfigSync) {
                AstraHUDConfig updated = AstraFromFFSettings(settingsCopy);
                AstraConfigSyncCallback syncCB = gOnConfigSync;
                dispatch_async(dispatch_get_main_queue(), ^{
                    syncCB(updated);
                });
            }
        }
    }

    if (atomic_load(&gPaused)) {
        if (!atomic_exchange(&gLastFrameBlank, true)) {
            SBOverlayClearVectorFrame();
        }
        return;
    }

    // Match 120Hz VSync CADisplayLink cadence for minimal ESP camera-pan latency
    uint64_t gameDiv = inMatch ? 1 : (attached ? 12 : 120);
    if ((gLoopCounter % gameDiv) == 0 || !gGameQueue) {
        AstraEnsureQueues();
        if (!atomic_exchange(&gGameTickBusy, true)) {
            dispatch_async(gGameQueue, ^{
                AstraRunGameTickAsync();
                atomic_store(&gGameTickBusy, false);
            });
        }
    }
}

#pragma mark - Public API

void AstraHUDLaunch(AstraHUDConfig initialConfig,
                    AstraStatusCallback onStatus,
                    AstraConfigSyncCallback onConfigSync,
                    AstraLogCallback onLog) {
    AstraInstallLifecycleGuards();
    AstraEnsureQueues();

    gOnStatus = [onStatus copy];
    gOnConfigSync = [onConfigSync copy];
    gOnLog = [onLog copy];
    AstraStoreSettings(AstraToFFSettings(initialConfig));

    dispatch_async(gWorkQueue, ^{
        FFHUDSettings launchSettings = AstraCopySettingsSnapshot();
        if (atomic_load(&gRunning)) {
            atomic_store(&gPaused, false);
            SBOverlaySetActive(YES);
            AstraStartAudioKeepalive();
            AstraEmitStatus(AstraPhaseRunning, 1.0f, @"ESP Overlay đã hiển thị lại", NO, 0, launchSettings.wideCamFOV, @"Sẵn sàng");
            return;
        }

        AstraEmitStatus(AstraPhaseInitializing, 0.06f, @"Đang khởi tạo KRW...", NO, 0, launchSettings.wideCamFOV, @"Đang chờ");

        if (!gKRWReady) {
            AstraEmitLog(@"[KRW] Bắt đầu khởi tạo kernel R/W...");
            int kr = krw_init(^(NSString *line) {
                AstraEmitLog(line);
            });
            if (kr != KRWStatusOK || !krw_is_ready()) {
                NSString *err = krw_last_error() ?: @"krw_init thất bại";
                AstraEmitLog([NSString stringWithFormat:@"[KRW] Lỗi: %@", err]);
                AstraEmitStatus(AstraPhaseFailed, 0.0f, err, NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Lỗi KRW");
                return;
            }
            gKRWReady = YES;
            AstraEmitLog(@"[KRW] Khởi tạo thành công");
        }

        AstraEmitStatus(AstraPhaseInitializing, 0.18f, @"Đang giải mã Kernel Layout & KASLR...", NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Đang chờ");
        NSString *targetErr = nil;
        if (!RCDemoResolveTarget(&targetErr)) {
            NSString *msg = targetErr ?: @"Không resolve được kernel target";
            AstraEmitLog([NSString stringWithFormat:@"[Target] Lỗi: %@", msg]);
            if (krw_is_ready()) krw_deinit();
            gKRWReady = NO;
            AstraEmitStatus(AstraPhaseFailed, 0.0f, msg, NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Lỗi Layout");
            return;
        }
        AstraEmitLog([NSString stringWithFormat:@"[Target] %@", AstraHUDDeviceLabel()]);

        AstraEmitStatus(AstraPhaseInitializing, 0.26f, @"Đang xác thực page-table (PMAP)...", NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Đang chờ");
        NSString *pmErr = nil;
        if (!FFProcMemInit(&pmErr)) {
            NSString *msg = pmErr ?: @"FFProcMemInit thất bại";
            AstraEmitLog([NSString stringWithFormat:@"[PMAP] Lỗi: %@", msg]);
            if (krw_is_ready()) krw_deinit();
            gKRWReady = NO;
            AstraEmitStatus(AstraPhaseFailed, 0.0f, msg, NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Lỗi PMAP");
            return;
        }
        AstraEmitLog(@"[PMAP] Đã xác thực page-table & aperture");

        AstraEmitStatus(AstraPhasePreparingSB, 0.32f, @"Đang chuẩn bị ESP Overlay trên SpringBoard...", NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Chờ Game");

        FFHUDSettings sbInitSettings = AstraCopySettingsSnapshot();
        dispatch_sync(dispatch_get_main_queue(), ^{
            CGFloat sc = [UIScreen mainScreen].scale;
            gCachedScreenScale = (sc >= 1.0 && sc <= 4.0) ? sc : 3.0;
        });
        NSString *sbErr = nil;
        if (!SBOverlayStart(&sbInitSettings, ^(float pct, NSString *stage) {
            AstraEmitStatus(AstraPhasePreparingSB, pct, stage, NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Chờ Game");
        }, ^(NSString *line) {
            AstraEmitLog(line);
        }, &sbErr)) {
            NSString *msg = sbErr ?: @"Không tạo được overlay trên SpringBoard";
            AstraEmitLog([NSString stringWithFormat:@"[SB] Lỗi: %@", msg]);
            FFProcMemInvalidateTarget();
            if (krw_is_ready()) krw_deinit();
            gKRWReady = NO;
            AstraEmitLog(@"[KRW] Đã đóng phiên sạch sau khi dừng khởi chạy");
            AstraEmitStatus(AstraPhaseFailed, 0.0f, msg, NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Lỗi SpringBoard");
            return;
        }

        AstraStartAudioKeepalive();

        atomic_store(&gRunning, true);
        atomic_store(&gPaused, false);
        atomic_store(&gLastFrameBlank, true);
        gLoopCounter = 0;
        gLastGamePollTick = 0;
        gLoggedProcMissOnce = NO;
        gLoggedModErrOnce = NO;
        gDidAutoDumpPID = -1;
        gConfirmedFacadePID = -1;
        gAutoRescanCount = 0;
        gLastRescanMs = 0;
        gLastTlbFlushMs = 0;
        gFacadeZeroCount = 0;
        atomic_store(&gDidAutoDumpMatch, false);
        atomic_store(&gDidAutoDumpZeroEnemies, false);
        SBOverlaySetTestOverlay(atomic_load(&gTestOverlayActive));

        AstraEmitStatus(AstraPhaseRunning, 1.0f, @"ESP Overlay đã bật • Vào Free Fire VN để sử dụng", NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Chờ Game");

        if (gTickTimer) {
            dispatch_source_cancel(gTickTimer);
            gTickTimer = nil;
        }
        gTickTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gWorkQueue);
        uint64_t intervalNs = 8333333ULL; // 120Hz (8.33ms) sampling synchronized with SpringBoard VSync CADisplayLink
        dispatch_source_set_timer(gTickTimer, dispatch_time(DISPATCH_TIME_NOW, intervalNs), intervalNs, 500 * NSEC_PER_USEC);
        dispatch_source_set_event_handler(gTickTimer, ^{
            AstraProcessOneTick();
        });
        dispatch_resume(gTickTimer);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 180 * NSEC_PER_MSEC), gGameQueue, ^{
            if (!atomic_load(&gRunning)) return;
            AstraEmitLog(SBOverlayReadbackDiagnostics());
        });
    });
}

void AstraHUDUpdateConfig(AstraHUDConfig config) {
    AstraStoreSettings(AstraToFFSettings(config));
}

void AstraHUDSetOrientationMode(NSInteger mode) {
    SBOrientationMode clamped = (mode >= 0 && mode <= 3) ? (SBOrientationMode)mode : SBOrientationAuto;
    if (!gWorkQueue) {
        SBOverlaySetOrientationMode(clamped);
        return;
    }
    dispatch_async(gWorkQueue, ^{
        SBOverlaySetOrientationMode(clamped);
    });
}

void AstraHUDSetFloatingVisible(BOOL visible) {
    if (!gWorkQueue) return;
    dispatch_async(gWorkQueue, ^{
        atomic_store(&gPaused, visible ? false : true);
        SBOverlaySetActive(visible);
        float fov = AstraCopySettingsSnapshot().wideCamFOV;
        if (visible) {
            AstraStartAudioKeepalive();
            AstraEmitStatus(AstraPhaseRunning, 1.0f, @"ESP Overlay đã bật", NO, 0, fov, @"Sẵn sàng");
        } else {
            SBOverlayClearVectorFrame();
            atomic_store(&gLastFrameBlank, true);
            AstraEmitStatus(AstraPhasePaused, 1.0f, @"Đã tạm ẩn ESP Overlay", NO, 0, fov, @"Tạm ẩn");
        }
    });
}

void AstraHUDShutdown(void) {
    atomic_store(&gRunning, false);
    atomic_store(&gPaused, true);
    if (gTickTimer) {
        dispatch_source_cancel(gTickTimer);
        gTickTimer = nil;
    }
    // Drain worker & game queues before destroying buffers, scene caches, or KRW handle
    if (gWorkQueue && dispatch_get_specific(kWorkQueueKey) == NULL) {
        dispatch_sync(gWorkQueue, ^{});
    }
    if (gGameQueue && dispatch_get_specific(kGameQueueKey) == NULL) {
        dispatch_sync(gGameQueue, ^{});
    }
    AstraStopAudioKeepalive();
    SBOverlayResetState();
    FFSceneResetState();
    FFProcMemInvalidateTarget();
    memset(&gGameProc, 0, sizeof(gGameProc));
    atomic_store(&gGameAttached, false);
    atomic_store(&gHasValidOffsets, false);
    atomic_store(&gLastInMatch, false);
    atomic_store(&gLastEnemies, 0);
    memset(&gGameOffsets, 0, sizeof(gGameOffsets));
    AstraResetSceneDebug(YES);
    gHasMetadataOffsets = NO;
    gHasCompleteDynamicOffsets = NO;
    gMetaWaitCount = 0;
    gLobbyMetaAttempts = 0;
    gInMatchMetaAttempts = 0;
    gLastLobbyMetaMs = 0;
    gLastInMatchMetaMs = 0;
    gOffsetsPID = -1;
    gOffsetsUFBase = 0;
    gResolvedPID = -1;
    gDidAutoDumpPID = -1;
    gConfirmedFacadePID = -1;
    gAutoRescanCount = 0;
    gLastRescanMs = 0;
    gLastTlbFlushMs = 0;
    gFacadeZeroCount = 0;
    if (krw_is_ready()) {
        krw_deinit();
    }
    gKRWReady = NO;
    AstraEmitStatus(AstraPhaseIdle, 0.0f, @"Đã dừng an toàn", NO, 0, AstraCopySettingsSnapshot().wideCamFOV, @"Chưa chạy");
}

void AstraHUDTriggerRespring(void (^onDone)(BOOL ok, NSString *message)) {
    dispatch_queue_t q = gWorkQueue ?: dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    dispatch_async(q, ^{
        AstraEmitLog(@"[AstraHUD] Đang dọn dẹp trước khi Respring...");
        atomic_store(&gRunning, false);
        atomic_store(&gPaused, true);
        if (gTickTimer) {
            dispatch_source_cancel(gTickTimer);
            gTickTimer = nil;
        }
        if (gGameQueue && dispatch_get_specific(kGameQueueKey) == NULL) {
            dispatch_sync(gGameQueue, ^{});
        }
        AstraStopAudioKeepalive();
        FFSceneResetState();
        SBOverlayResetState();

        BOOL ok = NO;
        NSString *msg = nil;
        RCDemoTarget tgt = RCDemoCurrentTarget();
        if (tgt == RCDemoTargetLegacy && rc_compat_init()) {
            const BOOL useSocket = krw_uses_socket_carrier();
            NSString *bulkErr = nil;
            if (useSocket || (RCBulkSessionAdmit(&bulkErr) && RCBulkSessionBegin(&bulkErr))) {
                int rc = rc_respring(^BOOL {
                    if (!useSocket) RCBulkSessionEnd(NULL);
                    if (krw_is_ready()) krw_deinit();
                    gKRWReady = NO;
                    return YES;
                });
                if (rc != 0 && !useSocket) RCBulkSessionEnd(NULL);
                ok = (rc == 0);
                msg = ok ? @"Đang Respring SpringBoard..." : @"Respring thất bại trên Legacy";
            } else {
                msg = bulkErr ?: @"Bulk session lỗi khi Respring";
            }
        } else {
            // Safely release KRW cleanly without risky exit hook on Duo
            if (krw_is_ready()) krw_deinit();
            gKRWReady = NO;
            ok = YES;
            msg = @"Đã đóng phiên sạch. Vào Cài đặt hoặc mở lại AstraHUD để khởi chạy mới.";
        }

        if (onDone) {
            dispatch_async(dispatch_get_main_queue(), ^{
                onDone(ok, msg ?: @"");
            });
        }
    });
}

void AstraHUDSetTestOverlayEnabled(BOOL enabled) {
    atomic_store(&gTestOverlayActive, enabled ? true : false);
    SBOverlaySetTestOverlay(enabled);
    if (!enabled && gWorkQueue) {
        dispatch_async(gGameQueue ?: gWorkQueue, ^{
            if (!atomic_load(&gLastInMatch)) {
                SBOverlayClearVectorFrame();
                atomic_store(&gLastFrameBlank, true);
            }
        });
    }
}

void AstraHUDRunDiagnosticsAndTestOverlay(void) {
    if (!atomic_load(&gRunning)) {
        AstraEmitLog(@"[Diag] Hãy nhấn \"Khởi Chạy ESP Overlay\" trước khi Dump RAM & Kiểm Tra.");
        return;
    }
    dispatch_queue_t q = gGameQueue ?: gWorkQueue;
    dispatch_async(q, ^{
        AstraEmitLog(SBOverlayReadbackDiagnostics());

        if (gGameProc.pid > 1 && atomic_load(&gHasValidOffsets)) {
            FFSceneDumpRAM(&gGameProc, &gGameOffsets, ^(NSString *line) {
                AstraEmitLog(line);
            });
        } else {
            AstraEmitLog([NSString stringWithFormat:@"[RAM-DUMP] Chưa gắn FF VN hoặc chưa có offset (pid=%d, validOff=%d)",
                          (int)gGameProc.pid, atomic_load(&gHasValidOffsets) ? 1 : 0]);
        }
    });
}

NSString *AstraHUDDeviceLabel(void) {
    if (!krw_is_ready()) return @"Chưa khởi tạo KRW";
    RCDemoTarget tgt = RCDemoCurrentTarget();
    KRWInfo info = krw_info();
    NSString *bits = (tgt == RCDemoTargetDuo) ? @"42-bit Duo" :
                     (tgt == RCDemoTargetLegacy ? @"39-bit Legacy" : @"Unsupported");
    return [NSString stringWithFormat:@"%@ • Slide 0x%llx", bits, info.kernelSlide];
}
