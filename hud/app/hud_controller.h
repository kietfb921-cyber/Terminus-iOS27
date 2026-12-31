#import <Foundation/Foundation.h>
#import <stdbool.h>
#import <stdint.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    bool espEnabled;
    bool showBots;
    bool showLine;
    bool showBox;
    bool showHP;
    bool showName;
    bool showDistance;
    bool showSkeleton;
    float espMaxDistance;
    bool wideCamEnabled;
    float wideCamFOV;
    bool aimEnabled;
    bool silentAimEnabled;
    bool speedFireEnabled;
    bool noRecoilEnabled;
    bool noSpreadEnabled;
    bool noReloadEnabled;
    bool hideFromCapture;
    bool showAimFov;
    bool aimIgnoreBots;
    float aimFovRadius;
    int32_t aimBone;
    int32_t aimTrigger;
    bool randomBoneEnabled;
} AstraHUDConfig;

typedef NS_ENUM(NSInteger, AstraPhase) {
    AstraPhaseIdle = 0,
    AstraPhaseInitializing = 1,
    AstraPhasePreparingSB = 2,
    AstraPhaseRunning = 3,
    AstraPhasePaused = 4,
    AstraPhaseFailed = 5,
};

typedef void (^AstraStatusCallback)(AstraPhase phase,
                                    float progress,
                                    NSString *status,
                                    BOOL inMatch,
                                    int32_t enemyCount,
                                    float liveFOV,
                                    NSString *offsetSource);
typedef void (^AstraConfigSyncCallback)(AstraHUDConfig updatedConfig);
typedef void (^AstraLogCallback)(NSString *line);

/// Initializes kernel telemetry + SpringBoard floating icon/menu and starts the 30Hz HUD loop.
void AstraHUDLaunch(AstraHUDConfig initialConfig,
                    AstraStatusCallback onStatus,
                    AstraConfigSyncCallback onConfigSync,
                    AstraLogCallback onLog);

/// Updates active settings from SwiftUI into the HUD engine immediately.
void AstraHUDUpdateConfig(AstraHUDConfig config);

/// Updates screen orientation mode (0 = Auto, 1 = LandscapeLeft, 2 = LandscapeRight, 3 = Portrait).
void AstraHUDSetOrientationMode(NSInteger mode);

/// Shows or hides the SpringBoard floating icon & ESP overlay cleanly without restarting.
void AstraHUDSetFloatingVisible(BOOL visible);

/// Stops loops, hides overlays, stops background keepalive, and restores KRW safely.
void AstraHUDShutdown(void);

/// Safely cleans up KRW/overlays and restarts SpringBoard if requested.
void AstraHUDTriggerRespring(void (^ _Nullable onDone)(BOOL ok, NSString *message));

/// Draws a diagnostic test frame directly onto overlayWin + logs SpringBoard RAM readback & FF [RAM-DUMP].
void AstraHUDRunDiagnosticsAndTestOverlay(void);

/// Toggles diagnostic overlay test graphics on/off.
void AstraHUDSetTestOverlayEnabled(BOOL enabled);

/// Returns human-readable kernel layout status (39-bit / 42-bit / pending).
NSString *AstraHUDDeviceLabel(void);

NS_ASSUME_NONNULL_END
