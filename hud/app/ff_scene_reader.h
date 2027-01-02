#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <stdint.h>
#import "ff_dynamic_offsets.h"

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    BOOL espEnabled;
    BOOL showBots;
    BOOL showLine;
    BOOL showBox;
    BOOL showHP;
    BOOL showName;
    BOOL showDistance;
    BOOL showSkeleton;
    float espMaxDistance; // 50.0 .. 500.0 meters (default 300.0)
    BOOL wideCamEnabled;
    float wideCamFOV;     // 50.0 .. 115.0 (default 60.0)
    BOOL aimEnabled;      // aimbot: camera harness focus via GBLBPEIBBFE (Player+0x6f0)
    BOOL silentAimEnabled;// silent aim: camera-decoupled bullet bend via weapon AMLKJPOJPCL vtable gadget
    BOOL fastReloadEnabled;// reload scale factor (0.1f / QBL)
    BOOL noReloadEnabled;  // bypass reload (ShootNoReload +0x111 / QBL)
    BOOL hideFromCapture; // hide ESP & FOV from screenshot, screen recording & screen share (default YES)
    BOOL showAimFov;      // draw centered FOV circle
    BOOL aimIgnoreBots;   // skip bot targets in aimbot (default NO)
    float aimFovRadius;   // screen points radius: 40.0 .. 260.0 (default 110.0)
    int32_t aimBone;      // 0 = Head, 1 = Neck, 2 = Belly/Spine
    int32_t aimTrigger;   // 0 = Always, 1 = Fire, 2 = Scope, 3 = Fire+Scope (default 3)
    BOOL randomBoneEnabled; // randomize head/neck/chest bursts with head priority (default NO)
} FFHUDSettings;

typedef struct {
    float x, y, z;
} FFVec3;

typedef struct {
    BOOL valid;
    BOOL occluded; // behind wall / gloo wall
    CGPoint screenPos;
} FFBonePoint;

#define FF_MAX_PLAYERS 64

typedef struct {
    uint64_t playerPtr;
    int32_t hp;
    int32_t maxHp;
    float distanceMeters;
    BOOL isTeammate;
    BOOL isDead;
    BOOL engineVisible;
    BOOL hasHead;
    BOOL hasRoot;
    CGPoint headScreen;
    CGPoint rootScreen;
    CGRect box2D;
    BOOL hasBox2D;
    FFBonePoint bones[FFBoneCount];
    char name[64];
} FFPlayerSnapshot;

typedef struct {
    BOOL inMatch;
    BOOL attached;
    pid_t gamePID;
    int32_t playerCount;
    int32_t totalEnemyCount;
    int32_t rawPlayerCount;
    BOOL aimLocked;
    BOOL silentAimLocked;
    BOOL localFiring;
    FFVec3 cameraPos;
    float currentFOV;
    FFPlayerSnapshot players[FF_MAX_PLAYERS];
    char debugReason[48];
    char featureLog[192];
} FFSceneSnapshot;

/// Reads a single frame of live match entities, camera view-projection matrix,
/// bone hierarchies, and IceWall occlusion into `outScene`.
/// Also updates Camera FOV cleanly in writable heap memory when `wideCamEnabled` is toggled.
BOOL FFSceneReadFrame(const FFTargetProcessInfo *procInfo,
                      const FFGameOffsets *offsets,
                      const FFHUDSettings *settings,
                      CGSize screenPointsSize,
                      FFSceneSnapshot *outScene);

/// Resets cross-match cached FOV/aim target/type caches when stopping or detaching.
void FFSceneResetState(void);

/// High-frequency Bullet Track micro-pulse after frame render/push while firing.
void FFSilentAimPostRenderPulse(const FFGameOffsets * _Nullable off, BOOL silentEnabled, BOOL aimEnabled);

/// Reports live vtable gadget patch state (`YES` if weapon vtable+0xd88 is actively redirected) and short status text.
BOOL FFGetSilentVtableStatus(char * _Nullable outReason, size_t outReasonSize);

/// Dumps live Free Fire classes (CurrentGame, CurrentMatchGame, m_Match, nativeCam)
/// and counts/first elements of all collections on m_Match + m_ReplicationEntitis to log.
void FFSceneDumpRAM(const FFTargetProcessInfo *procInfo,
                    const FFGameOffsets *offsets,
                    void (^logger)(NSString *line));

NS_ASSUME_NONNULL_END
