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
    BOOL wideCamEnabled;
    float wideCamFOV; // e.g. 50.0 .. 115.0 (default 60.0)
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
    int32_t rawPlayerCount;
    FFVec3 cameraPos;
    float currentFOV;
    FFPlayerSnapshot players[FF_MAX_PLAYERS];
    char debugReason[48];
} FFSceneSnapshot;

/// Reads a single frame of live match entities, camera view-projection matrix,
/// bone hierarchies, and IceWall occlusion into `outScene`.
/// Also updates Camera FOV cleanly in writable heap memory when `wideCamEnabled` is toggled.
BOOL FFSceneReadFrame(const FFTargetProcessInfo *procInfo,
                      const FFGameOffsets *offsets,
                      const FFHUDSettings *settings,
                      CGSize screenPointsSize,
                      FFSceneSnapshot *outScene);

/// Dumps live Free Fire classes (CurrentGame, CurrentMatchGame, m_Match, nativeCam)
/// and counts/first elements of all collections on m_Match + m_ReplicationEntitis to log.
void FFSceneDumpRAM(const FFTargetProcessInfo *procInfo,
                    const FFGameOffsets *offsets,
                    void (^logger)(NSString *line));

NS_ASSUME_NONNULL_END
