#import <Foundation/Foundation.h>
#import <stdint.h>
#import "ff_proc_mem.h"

NS_ASSUME_NONNULL_BEGIN

typedef enum : NSUInteger {
    FFBoneHead = 0,
    FFBoneNeck,
    FFBoneSpine,
    FFBoneHips,
    FFBoneLeftShoulder,
    FFBoneRightShoulder,
    FFBoneLeftUpperArm,
    FFBoneRightUpperArm,
    FFBoneLeftForeArm,
    FFBoneRightForeArm,
    FFBoneLeftHand,
    FFBoneRightHand,
    FFBoneLeftThigh,
    FFBoneRightThigh,
    FFBoneLeftFoot,
    FFBoneRightFoot,
    FFBoneLeftKnee,
    FFBoneRightKnee,
    FFBoneRoot,
    FFBoneCount
} FFBoneSlot;

#define FF_MAX_MATCH_PLAYER_DICTS 8
#define FF_MAX_MATCH_PLAYER_LISTS 4
#define FF_MAX_MATCH_PLAYER_HASHSETS 4
#define FF_MAX_TUNING_OFFSETS 32

typedef struct {
    BOOL valid;
    BOOL fromDynamicResolver;
    BOOL completeDynamic;
    BOOL hasCoreTypeDefs;
    BOOL hasMatchCollections;
    BOOL hasVerifiedTypeInfos;
    BOOL hasGunFeelTunings;
    uint32_t resolvedAttrTid;
    uint32_t resolvedWeaponTid;
    uint32_t resolvedGunFeelTid;
    NSString * __unsafe_unretained _Nullable resolvedSourceSummary; // internal use only

    // Unity C++ Engine internals
    uint64_t cameraManagerRVA;          // TagManager (0xbfb8c38)
    uint64_t cameraManagerVecRVA;       // GetCameraManager (0xbece3b0: active cameras vec)
    uint64_t instanceIdFlagRVA;         // 0xbfb88e8
    uint64_t instanceIdOpenHashRVA;     // 0x0bfb88e0
    uint64_t instanceIdTreeRVA;         // 0x0bfb88d8
    uint32_t cameraWorldToCamOffset;
    uint32_t cameraProjectionOffset;
    uint32_t cameraFieldOfViewOffset;
    uint32_t cameraDirtyFlagsOffset;
    uint32_t transformDataOffset;
    uint32_t transformIndexOffset;

    // IL2CPP Global Roots
    uint64_t gameFacadeTypeInfoRVA;
    uint64_t matchGameTypeInfoRVA;      // 0x0b9ffef0 (COW.MatchGame)
    uint64_t baseGameTypeInfoRVA;       // 0x0b9f4378 (GCommon.BaseGame -> static+0x8 sAllEntities)
    uint64_t playerTypeInfoRVA;         // 0x0ba02268 (COW.GamePlay.Player)
    uint64_t weaponTypeInfoRVA;         // COW.GamePlay.LLKBKJNHFAO
    uint32_t il2cppClassStaticFieldsOffset; // 0xb8
    uint32_t il2cppClassNameOffset;         // 0x10

    // GameFacade -> MatchGame -> Match
    uint32_t gameFacadeCurrentMatchGameOffset; // +0x8
    uint32_t matchGameMatchOffset;              // +0x90
    uint32_t matchGameCamControllerOffset;      // +0xe0
    uint32_t matchGameReplicationEntitiesOffset;// +0xc8
    uint32_t camControllerGameCameraOffset;     // +0x20
    uint32_t camControllerListOffset;           // +0x40 (CameraControllerBase[])
    uint32_t camControllerTypeIndexOffset;      // +0x48 (int32 active index)
    uint32_t camControllerFollowCamOffset;      // +0x58
    uint32_t camControllerCachedTransformOffset;// +0x40 (CameraControllerBase.CachedCameraTransfrom)
    uint32_t followCamBackOffset;               // +0x80
    uint32_t followCamFOVOffset;                // +0x84
    uint32_t followCamNeedUpdateOffset;         // +0xb1
    uint32_t followCamFovLerpOffset;            // +0x130 (INFAMJJMHMD*)
    uint32_t fovLerpActiveOffset;               // +0x10
    uint32_t fovLerpCurOffset;                  // +0x14
    uint32_t fovLerpDestOffset;                 // +0x18
    uint32_t fovLerpSpeedOffset;                // +0x1c

    // Match Player collections (discovered dynamically)
    uint32_t matchLocalPlayerOffset;            // +0xd8
    uint32_t matchPlayerDictCount;
    uint32_t matchPlayerDictOffsets[FF_MAX_MATCH_PLAYER_DICTS];
    uint32_t matchPlayerDictEntryStrides[FF_MAX_MATCH_PLAYER_DICTS];
    uint32_t matchPlayerDictValueOffsets[FF_MAX_MATCH_PLAYER_DICTS];
    uint32_t matchPlayerListCount;
    uint32_t matchPlayerListOffsets[FF_MAX_MATCH_PLAYER_LISTS];
    uint32_t matchPlayerHashSetCount;
    uint32_t matchPlayerHashSetOffsets[FF_MAX_MATCH_PLAYER_HASHSETS];

    // Player & ReplicationEntity fields
    uint32_t playerPRIDataPoolOffset;           // +0x70
    uint32_t priDataPoolDatasOffset;            // +0x10
    uint32_t priDataValueOffset;                // +0x18
    uint32_t playerAttributesOffset;            // +0x7e8
    uint32_t playerAimAssistOffset;             // +0x6b8 (OJEPLDGCFEF)
    uint32_t camBaseSpringRecoilOffset;         // +0x48 (NNBIBGIFEJP on CameraControllerBase)
    uint32_t camBaseShakeCtrlOffset;            // +0x50 (OJONAJONOAI on CameraControllerBase)
    uint32_t attrFireIntervalScaleOffset;       // PlayerAttributes.get_FireIntervalScale
    uint32_t attrFireIntervalScaleTwoOffset;    // PlayerAttributes.get_FireIntervalScaleTwo
    uint32_t attrScatterRateOffset;             // PlayerAttributes.GetScatterRate
    uint32_t attrScatterObjOffsets[8];          // PlayerAttributes ODCGOPGCDFF fields
    uint32_t attrScatterObjCount;
    uint32_t odcgFloatOffset;                   // plain float field inside ODCGOPGCDFF
    uint32_t attackableIsDeadOffset;            // +0x7c
    uint32_t playerIsReallyDeadOffset;          // +0xb04
    uint32_t playerNickNameOffset;              // +0x508
    uint32_t playerTeamIndexOffset;             // +0x4a8
    uint32_t playerUserIDOffset;                // +0x470 (uint64)
    uint32_t playerTeamByteOffset;              // +0x488 (uint8)
    uint32_t playerIsClientBotOffset;           // +0x518 (bool)
    uint32_t playerIsSamoAIOffset;              // +0x519 (bool)
    uint32_t playerIsHangUpBotOffset;           // +0xb9a (bool)
    uint32_t playerFrozenKnockDownOffset;       // +0xe8  (bool)
    uint32_t playerKnockDownBleedGSOffset;      // +0x13c9 (bool)
    uint32_t playerPhsxDataOffset;              // +0x2178 (motion state object)
    uint32_t playerHeadTFOffset;                // +0x720 (GetHeadTF node)
    uint32_t playerEnableUserControlOffset;     // +0x102d (bool)
    uint32_t playerIsAuxAimingOffset;           // +0x6d0 (bool)
    uint32_t playerIsVisibleFlagOffset;         // +0xb78
    uint32_t playerIsLocalFlagOffset;           // decoded from IsLocalPlayer()
    uint32_t playerFollowCamOffset;             // +0x710
    uint32_t playerMainCamTransformOffset;      // +0x460 (MainCameraTransform)
    uint32_t playerAimRotationOffset;           // +0x68c (Quaternion orientation)
    uint32_t playerAuxAimRotOffset;             // +0x6a8 (Quaternion secondary orientation)
    uint32_t playerPrevAimRotOffset;            // +0x1c84
    uint32_t playerCurrentAimRotOffset;         // +0x1c94
    uint32_t playerTargetAimRotOffset;          // +0x1ca4
    uint32_t playerAimLerpTimestampOffset;      // +0x1d00
    uint32_t playerAimLerpFlagOffset;           // +0x1d0d
    uint32_t playerSightCameraRotOffset;        // +0x6f0 (camera focus controller)
    uint32_t gblbSightFlagOffset;               // +0x10
    uint32_t gblbHipFlagOffset;                 // +0x11
    uint32_t gblbTargetPosOffset;               // +0x14 (Vector3 focus target)
    uint32_t gblbDurationOffset;                // +0x30 (float duration)
    uint32_t gblbElapsedOffset;                 // +0x34 (float elapsed)
    uint32_t playerUserControlHandlerOffset;    // +0x548 (UserControlHandler)
    uint32_t playerActiveUISightingWeaponOffset;// +0x678 (ActiveUISightingWeapon)
    uint32_t playerActiveWeaponOffset;          // +0x1970 (CEMHJOIHAHH ActiveWeapon on Player)
    uint32_t playerItemMgrOffset;               // +0x7c0 (item container)
    uint32_t uchRawDataCacheOffset;             // +0x28 (float[] m_RawDataCache)
    uint32_t uchCachedButtonsOffset;            // +0xd0 (VirtualButton[] m_CachedButtons)
    uint32_t vbLastPressedFrameOffset;          // +0x1c (int32 m_LastPressedFrame)
    uint32_t vbReleasedFrameOffset;             // +0x20 (int32 m_ReleasedFrame)
    uint32_t vbPressedOffset;                   // +0x24 (bool m_Pressed)
    uint32_t itemMgrMainItemOffset;             // +0xa0 (active item)
    uint32_t itemMgrAltItemOffset;              // +0xa8 (secondary item)
    uint32_t itemMgrUseAltFlagOffset;           // +0x160 (bool selector)
    uint32_t weaponStateMgrOffset;              // +0x90 (action state machine)
    uint32_t weaponStateCurFiringOffset;        // +0x20 (bool active action state)
    uint32_t weaponIsSightingOffset;            // +0x748 (bool scope state)
    uint32_t playerIsFiringOffset;              // deprecated legacy slot
    uint32_t playerLastFireTimeOffset;          // +0x19ec (float LastFireBtnDownTime)
    uint32_t playerAvatarManagerOffset;         // +0x7f0 (AvatarManager)
    uint32_t avatarMgrRendererDictOffset;       // +0x120 (Dictionary<K, Slot> -> Slot+0x10 Renderer)
    uint32_t avatarMgrVisibleOffset;            // +0x239 (bool visible state)
    uint32_t rendererVisibleByteOffset;         // +0x129 (native Unity::Renderer flag)
    uint8_t  rendererVisibleBitMask;            // 0x10 (bit 4 in Unity::Renderer)
    uint32_t rendererSceneHandleOffset;         // +0x168 (native Unity::Renderer != -1)
    uint32_t followCamRotationOffset;           // +0x150 (Quaternion on FollowCamera)

    // TransformNode wrapper & Entity transform cache
    uint32_t transformNodeTransformOffset;      // +0x10
    uint32_t entityCachedTransformDictOffset;   // +0x48 (GCommon.Entity.m_cachedTransformNodeDic)

    // Skeleton Bone Transform / TransformNode field offsets on Player
    uint32_t boneOffsets[FFBoneCount];
    uint32_t eagerBoneOffsets[FFBoneCount];
    uint32_t spineChestOffset;                  // +0xa88 (get_ShoulderBoneTransform -> bone_Spine1)
    BOOL boneIsRawTransform[FFBoneCount];

    // JOACEPLLDFP bone resolver dictionary on Player (+0x16b8 -> +0x10 Dict<string, ADMNGLOGIDL>)
    uint32_t playerBoneResolverOffset;          // +0x16b8
    uint32_t boneResolverDictOffset;            // +0x10

    // Live PhysX crosshair raycast results & Silent Aim targets on Player
    uint32_t playerLastUpdateAimingTimeOffset;  // +0xf14 (float DIAAHLHEFCM)
    uint32_t playerLastAimInfoOffset;           // +0xf18 (COW.GamePlay.JNHPMNJDKEN*)
    uint32_t playerAuxAimInfoOffset;            // +0xf20 (COW.GamePlay.JNHPMNJDKEN* BDIDJEBPDHD)
    uint32_t playerLastAimAdjustedOffset;       // +0xf28 (bool LastAimingInfoFromWeaponAdjusted)
    uint32_t playerAimAdjustWaitFlagOffset;     // +0xf29 (bool GJBBOBBABLN)
    uint32_t playerForceUpdateAimingFlagOffset; // +0xf2a (bool OMCJJKEFDPC)
    uint32_t playerLastAimTargetOffset;         // +0xf30 (FDAJGPHKDCE* Attackable target or 0 if obstacle)
    uint32_t playerEAimAssistOffset;            // +0x6e0 (COW.EAimAssist AEMKEONCNGA)
    uint32_t playerHeadColliderOffset;          // +0x7b8 (UnityEngine.Collider HeadCollider)

    uint32_t aimAssistHeuristicOffset;          // +0x18 (OJEPLDGCFEF -> OOHBDOBKPCP* JODOIJMAOBG)
    uint32_t heuristicTargetEntityOffset;       // +0x18 (OOHBDOBKPCP -> FDAJGPHKDCE*)

    uint32_t aimInfoGameObjOffset;              // +0x18 (UnityEngine.GameObject)
    uint32_t aimInfoColliderOffset;             // +0x20 (UnityEngine.Collider)
    uint32_t aimInfoPointOffset;                // +0x28 (Vector3 hitPoint)
    uint32_t aimInfoNormalOffset;               // +0x34 (Vector3 hitNormal)
    uint32_t aimInfoStartPosOffset;             // +0x40 (Vector3 startPos)
    uint32_t aimInfoTraceVecOffset;             // +0x4c (Vector3 traceVec)
    uint32_t aimInfoHitPartOffset;              // +0x58 (int32_t HitPart)
    uint32_t aimInfoDistanceOffset;             // +0x5c (float distance)

    // Weapon (LLKBKJNHFAO) / Trace (MMEKAHLMNPB) / GunFeel (COW.WeaponGunFeelProfileData)
    uint32_t weaponMmekOffset;                  // +0x80 (HFCAFDGAPDF / MMEKAHLMNPB*)
    uint32_t weaponStateObjOffset;              // +0x90 (BOCJHNFAEKF / OFEEECJACGL*)
    uint32_t weaponStateIsFiringOffset;         // +0x20 (bool live IsFiring inside OFEEECJACGL)
    uint32_t weaponSubStatOffset;               // +0x848 (HLNFKKHFNOK on BMPIOKOEOKK / APJFAEELCKH / JKCDOBEMEAN / CBEPKAHGBFJ)
    uint32_t weaponHitInfoOffset;               // +0x878 (NFBCILJMOGB on BMPIOKOEOKK)
    uint32_t bmpiUseLastAimOffset;              // +0x880 (APBAFOILCHB on BMPIOKOEOKK)
    uint32_t weaponTssFireIntervalOffset;       // +0x330 (BCOBEBDNODK on LLKBKJNHFAO)
    uint32_t weaponTssScatterOffset;            // +0x4c8 (PBJLBAFKIND on LLKBKJNHFAO)
    uint32_t weaponSubStatFloatOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t weaponSubStatFloatCount;
    uint32_t weaponSubStatScatterOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t weaponSubStatScatterCount;
    uint32_t mmekAimInfoOffset;                 // +0x28 (JNHPMNJDKEN* IEFKFCPGDGH)
    uint32_t mmekOriginOffset;                  // +0x40 (Vector3 EDFNKLJIIHN)
    uint32_t weaponGunFeelOffset;               // +0x328 (COW.WeaponGunFeelProfileData*)
    uint32_t playerRecoilTimer1Offset;          // +0x113c (float recoil kick timer 1 + Vector2 at +0x1140)
    uint32_t playerRecoilTimer2Offset;          // +0x114c (float recoil kick timer 2 + Vector2 at +0x1150)
    // Saved combat getter/setter addresses for instant (<0.5ms) zero-metadata in-match probing
    uint64_t fnAttrFireInterval1;
    uint64_t fnAttrFireInterval1Set;
    uint64_t fnAttrFireInterval2;
    uint64_t fnAttrFireIntervalSkill;
    uint64_t fnAttrScatterRate;
    uint64_t fnWpnFireInterval1;                // LLKBKJNHFAO::LFPFBFJBDIP
    uint64_t fnWpnFireInterval2;                // LLKBKJNHFAO::GMPHCAKHNFK
    uint64_t fnWpnScatter;                      // LLKBKJNHFAO::KGLCPMPEILO
    uint64_t fnWpnScatter2;                     // LLKBKJNHFAO::IKMJNIOMNGF
    uint64_t fnWpnScatter3;                     // LLKBKJNHFAO::IAAJBIOHJBG
    uint64_t fnWpnScatter4;                     // LLKBKJNHFAO::LOEJLCIIFJO
    uint64_t fnWpnGunFeelGetter;                // LLKBKJNHFAO::LCIEDDAOEIC
    uint64_t fnBmpiFireInterval1;               // BMPIOKOEOKK::LFPFBFJBDIP
    uint64_t fnBmpiFireInterval2;               // BMPIOKOEOKK::GMPHCAKHNFK
    uint64_t fnBmpiScatter;                     // BMPIOKOEOKK::KGLCPMPEILO
    uint64_t fnJkcdFireInterval1;               // JKCDOBEMEAN::LFPFBFJBDIP
    uint64_t fnJkcdFireInterval2;               // JKCDOBEMEAN::GMPHCAKHNFK
    uint64_t fnJkcdScatter;                     // JKCDOBEMEAN::KGLCPMPEILO
    uint64_t fnCbepFireInterval1;               // CBEPKAHGBFJ::LFPFBFJBDIP
    BOOL hasFullCombatTunings;                  // YES once attr/weapon speed+scatter+recoil resolved in-match

    uint32_t springPosMagOffset;                // +0x1c (NNBIBGIFEJP float)
    uint32_t springPosActiveOffset;             // +0x28 (NNBIBGIFEJP bool)
    uint32_t springOscActiveOffset;             // +0x30 (NNBIBGIFEJP bool)
    uint32_t springOscVecOffset;                // +0x3c (NNBIBGIFEJP float[4])
    uint32_t springRotActiveOffset;             // +0x55 (NNBIBGIFEJP bool)
    uint32_t springRotAngleOffset;              // +0x58 (NNBIBGIFEJP float2)
    uint32_t springRotVelOffset;                // +0x60 (NNBIBGIFEJP float2)
    uint32_t shakeCtrlActiveOffset;             // +0x3c (OJONAJONOAI bool)
    uint32_t shakeCtrlCurOffset;                // +0x30 (OJONAJONOAI float3)

    // Verified raw IL2CPP_TYPE_R4 (0x0c) tuning field offsets
    uint32_t attrFireIntervalOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t attrFireIntervalCount;
    uint32_t attrScatterOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t attrScatterCount;
    uint32_t attrRecoilOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t attrRecoilCount;
    uint32_t weaponFireIntervalOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t weaponFireIntervalCount;
    uint32_t weaponScatterOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t weaponScatterCount;
    uint32_t weaponRecoilOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t weaponRecoilCount;
    uint32_t gunFeelRecoilOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t gunFeelRecoilCount;
    uint32_t gunFeelScatterOffsets[FF_MAX_TUNING_OFFSETS];
    uint32_t gunFeelScatterCount;

    // No Reload / Infinite Ammo offsets & getters/setters
    uint32_t attrIsAmmoFreeOffset;              // +0x194 (<DPDNPMIPJGI>k__BackingField on PlayerAttributes)
    uint32_t attrReloadNoConsumeOffset;         // +0x110 (ReloadNoConsumeAmmoclip on PlayerAttributes)
    uint32_t attrShootNoReloadOffset;           // +0x111 (ShootNoReload on PlayerAttributes)
    uint32_t weaponCurAmmoOffset;               // +0x4a8 (PNPIKLCJFHC int32 on LLKBKJNHFAO)
    uint64_t fnAttrGetIsAmmoFree;
    uint64_t fnAttrSetIsAmmoFree;
    uint64_t fnWpnGetCurAmmo;
    uint64_t fnWpnSetCurAmmo;

    // Camera-decoupled Bullet-Bending Silent Aim (LLKBKJNHFAO vtable AMLKJPOJPCL + signed __TEXT getter gadget)
    uint32_t weaponAimVtableOffset;             // +0xd88 (slot 197 = 0x138 + slot*16 on LLKBKJNHFAO)
    uint64_t weaponOrigAimFn;                   // LLKBKJNHFAO::AMLKJPOJPCL VA
    uint64_t weaponLgbkFn;                      // LLKBKJNHFAO::LGBKKKEAOEF VA
    uint64_t silentGadgetFn;                    // signed __TEXT 4-float HFA getter returning s0..s3
    uint8_t  silentGadgetMode;                  // 0=none, 1=weapon+vecOff, 2=weapon+ptrOff->+vecOff, 3=staticTI+vecOff
    uint32_t silentGadgetPtrOff;
    uint32_t silentGadgetVecOff;
    uint64_t silentGadgetStaticTiRVA;

    // Reload speed & Server-safe SpeedFire lower bound
    uint64_t fnAttrGetReloadScale;              // PlayerAttributes::GetReloadScale / get_BuffWeaponReloadScale
    uint64_t fnAttrAddReloadScale;              // PlayerAttributes::AddReloadScale
    uint64_t fnPlayerReloadWeapon;              // Player::ReloadWeapon / OnWeaponReloadStarted
    uint32_t attrReloadScaleOffset;             // +0x17c float BuffWeaponReloadScale (default 1.0)
    uint8_t  reloadScaleIsFdiv;                 // 1=speed(>1 faster; caller fdiv), 2=duration(<1 faster; caller fmul), 0=unprobed
    float    gameVarFireIntervalLowerBound;     // GameVarDef::FireIntervalScaleBuffECA_AccumulateLowerBound
    float    gameVarTakeDmgFireIntervalCheck;   // GameVarDef::TakeDamageStartFireIntervalCheck
    uint8_t  gameVarCheckAll;                   // GameVarDef::IsCheckFireIntervalAll (or equivalent bool)
    uint8_t  gameVarCheckSniper;                // GameVarDef::IsCheckFireIntervalSniper
    uint64_t gameVarDefTiRVA;

    // Vtable-redirect No Spread (LLKBKJNHFAO::IAAJBIOHJBG +0xfa8, KGLCPMPEILO, LOEJLCIIFJO & MMEKAHLMNPB +0x1e8/+0x278)
    uint32_t weaponScatterVtableOffset;         // +0xfa8 (slot 231 = 0x138 + 231*16)
    uint64_t weaponOrigScatterFn;               // LLKBKJNHFAO::IAAJBIOHJBG VA
    uint32_t weaponScatterKglVtableOffset;      // LLKBKJNHFAO::KGLCPMPEILO(0) vtable slot
    uint64_t weaponOrigScatterKglFn;            // LLKBKJNHFAO::KGLCPMPEILO(0) VA
    uint32_t weaponScatterLoejVtableOffset;     // LLKBKJNHFAO::LOEJLCIIFJO(0) vtable slot
    uint64_t weaponOrigScatterLoejFn;           // LLKBKJNHFAO::LOEJLCIIFJO(0) VA
    uint64_t zeroFloatGadgetFn;                 // signed __TEXT `movi d0, #0 / fmov s0, wzr; ret` leaf gadget
    uint32_t mmekScatterVtableOff1;             // +0x1e8 on MMEKAHLMNPB (ray scatter dir modifier in EPKKNLCIBGO)
    uint32_t mmekScatterVtableOff2;             // +0x278 on MMEKAHLMNPB (shotgun scatter modifier in AILMANIELEA)
    uint64_t mmekOrigScatterFn1;                // MMEKAHLMNPB::vtable+0x1e8 VA
    uint64_t mmekOrigScatterFn2;                // MMEKAHLMNPB::vtable+0x278 VA
    uint64_t voidRetGadgetFn;                   // signed __TEXT `ret` leaf gadget

    // IceWall (Gloo Wall) offsets
    uint32_t iceWallLevelIceWallOffset;         // +0x90
    uint32_t levelIceWallPosOffset;             // +0x1ec
    uint32_t levelIceWallRotOffset;             // +0x1f8
    uint32_t levelIceWallOwnerOffset;           // +0x1a0
} FFGameOffsets;

/// Populates baseline offsets verified against FreeFireVN v1.135.1.
void FFPopulateBaselineOffsets(FFGameOffsets *outOffsets);

/// Dynamically resolves offsets from live UnityFramework + global-metadata.dat in target RAM,
/// using per-LC_UUID disk cache when available, and falling back to verified baselines per field.
BOOL FFResolveDynamicOffsets(const FFTargetProcessInfo *procInfo,
                             FFGameOffsets *outOffsets,
                             void (^ _Nullable logger)(NSString *line),
                             NSString * _Nullable * _Nullable outError);

/// Probes previously resolved combat method prologues (<0.5ms, zero metadata scan)
/// once iOS demand-pages those __TEXT pages into target RAM in-match.
BOOL FFProbeResidentCombatMethods(const FFTargetProcessInfo *procInfo,
                                  FFGameOffsets *ioOffsets,
                                  void (^ _Nullable logger)(NSString *line));

NS_ASSUME_NONNULL_END
