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
    FFBoneRoot,
    FFBoneCount
} FFBoneSlot;

#define FF_MAX_MATCH_PLAYER_DICTS 8
#define FF_MAX_MATCH_PLAYER_LISTS 4

typedef struct {
    BOOL valid;
    BOOL fromDynamicResolver;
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
    uint32_t il2cppClassStaticFieldsOffset; // 0xb8
    uint32_t il2cppClassNameOffset;         // 0x10

    // GameFacade -> MatchGame -> Match
    uint32_t gameFacadeCurrentMatchGameOffset; // +0x8
    uint32_t matchGameMatchOffset;              // +0x90
    uint32_t matchGameCamControllerOffset;      // +0xe0
    uint32_t matchGameReplicationEntitiesOffset;// +0xc8
    uint32_t camControllerGameCameraOffset;     // +0x20
    uint32_t camControllerFollowCamOffset;      // +0x58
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

    // Player & ReplicationEntity fields
    uint32_t playerPRIDataPoolOffset;           // +0x70
    uint32_t priDataPoolDatasOffset;            // +0x10
    uint32_t priDataValueOffset;                // +0x18
    uint32_t playerAttributesOffset;            // +0x7e8
    uint32_t attackableIsDeadOffset;            // +0x7c
    uint32_t playerIsReallyDeadOffset;          // +0xb04
    uint32_t playerNickNameOffset;              // +0x508
    uint32_t playerTeamIndexOffset;             // +0x4a8
    uint32_t playerIsVisibleFlagOffset;         // +0xb78
    uint32_t playerIsLocalFlagOffset;           // decoded from IsLocalPlayer()
    uint32_t playerFollowCamOffset;             // +0x710
    uint32_t playerMainCamTransformOffset;      // +0x460 (MainCameraTransform)
    uint32_t playerAimRotationOffset;           // +0x68c (Quaternion aim rotation, shadow-checked!)
    uint32_t playerAuxAimRotOffset;             // +0x6a8 (<OKOONBOMFOO> AuxAimRotation)
    uint32_t playerPrevAimRotOffset;            // +0x1c84 (CNPEIKPCKFO)
    uint32_t playerCurrentAimRotOffset;         // +0x1c94 (Quaternion m_CurrentAimRotation)
    uint32_t playerTargetAimRotOffset;          // +0x1ca4 (AMEGBCAGNAJ)
    uint32_t playerAimLerpTimestampOffset;      // +0x1d00 (BIOKCGLKKMK)
    uint32_t playerAimLerpFlagOffset;           // +0x1d0d (OBAEKFJCADP)
    uint32_t playerIsFiringOffset;              // +0x5ec (bool firing state)
    uint32_t playerLastFireTimeOffset;          // +0x19ec (float LastFireBtnDownTime)
    uint32_t playerAvatarManagerOffset;         // +0x7c0 (OBLDMCJDNGE)
    uint32_t avatarMgrRendererDictOffset;       // +0x120 (Dictionary<K, Slot> -> Slot+0x10 Renderer)
    uint32_t avatarMgrVisibleOffset;            // +0x239 (bool visible state)
    uint32_t rendererVisibleByteOffset;         // +0x129 (native Unity::Renderer flag)
    uint8_t  rendererVisibleBitMask;            // 0x10 (bit 4 in Unity::Renderer)
    uint32_t rendererSceneHandleOffset;         // +0x168 (native Unity::Renderer != -1)
    uint32_t followCamRotationOffset;           // +0x150 (Quaternion on FollowCamera)

    // TransformNode wrapper
    uint32_t transformNodeTransformOffset;      // +0x10

    // Skeleton Bone Transform / TransformNode field offsets on Player
    uint32_t boneOffsets[FFBoneCount];
    BOOL boneIsRawTransform[FFBoneCount];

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

NS_ASSUME_NONNULL_END
