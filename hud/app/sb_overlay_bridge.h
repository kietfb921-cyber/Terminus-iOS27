#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "ff_scene_reader.h"
#import "hud_renderer.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SBOrientationMode) {
    SBOrientationAuto = 0,
    SBOrientationLandscapeLeft,
    SBOrientationLandscapeRight,
    SBOrientationPortrait,
};

typedef struct {
    BOOL isActive;
    BOOL menuOpen;
    SBOrientationMode orientationMode;
    NSInteger effectiveOrientation; // 1 = Portrait, 3 = LandscapeLeft, 4 = LandscapeRight
    CGSize portraitBounds;          // base Portrait dimensions (W < H)
    CGSize logicalScreenSize;       // adjusted for current orientation
    float sliderFOV;
    BOOL sliderFOVChanged;
    BOOL settingsChanged;
} SBLiveHUDState;

/// Initializes SpringBoard native Retina GPU vector overlay window (`CALayer`/`CATextLayer`)
/// in a single safe parked RemoteCall session (works on both 39-bit Legacy and 42-bit Duo).
BOOL SBOverlayStart(FFHUDSettings *ioSettings,
                    void (^ _Nullable progress)(float pct, NSString *stage),
                    void (^ _Nullable logger)(NSString *line),
                    NSString * _Nullable * _Nullable outError);

/// Shows or hides the HUD overlay cleanly without restarting the session.
void SBOverlaySetActive(BOOL active);

/// Pushes a pure GPU vector ESP frame directly into SpringBoard's shared vector slots (zero PNG / zero blur).
void SBOverlayPushVectorFrame(const HUDVectorFrame * _Nullable frame);

/// Hides all active ESP & FOV vector layers in SpringBoard immediately.
void SBOverlayClearVectorFrame(void);

/// Polls SpringBoard active interface orientation and syncs screen-capture hiding.
void SBOverlayPollAndSync(FFHUDSettings *ioSettings,
                          BOOL gameAttached,
                          BOOL inMatch,
                          int32_t enemyCount,
                          NSString * _Nullable statusSummary,
                          SBLiveHUDState * _Nullable outState);

/// Returns YES while user is interacting inside SpringBoard (kept for API compatibility).
BOOL SBOverlayIsInteracting(void);

/// Sets screen orientation override mode (Auto / LandscapeLeft / LandscapeRight / Portrait).
void SBOverlaySetOrientationMode(SBOrientationMode mode);

/// Shows or hides the direct diagnostic test badge on `overlayWin`.
void SBOverlaySetTestOverlay(BOOL enabled);

/// Reads live SpringBoard overlay window/layer/slot state directly from SpringBoard RAM.
NSString *SBOverlayReadbackDiagnostics(void);

/// Resets local handle state (used on respring or termination).
void SBOverlayResetState(void);

NS_ASSUME_NONNULL_END
