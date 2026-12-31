#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "ff_scene_reader.h"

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
    float sliderFOV;                // latest FOV value read from SpringBoard UISlider
    BOOL sliderFOVChanged;
    BOOL settingsChanged;
} SBLiveHUDState;

/// Initializes SpringBoard windows (overlay canvas, 56x56 floating orb icon, frosted menu)
/// in a single safe parked RemoteCall session (works on both 39-bit Legacy and 42-bit Duo).
BOOL SBOverlayStart(FFHUDSettings *ioSettings,
                    void (^ _Nullable progress)(float pct, NSString *stage),
                    void (^ _Nullable logger)(NSString *line),
                    NSString * _Nullable * _Nullable outError);

/// Shows or hides all HUD windows cleanly (icon + overlay) without restarting the session.
void SBOverlaySetActive(BOOL active);

/// Pushes a newly rendered PNG frame buffer to SpringBoard's overlay image view with cropped frame rect.
/// Pass nil or empty data to clear to transparent.
void SBOverlayPushPNGFrame(NSData * _Nullable pngData, CGRect dirtyFramePt);

/// Polls SpringBoard button/slider events, updates menu labels/toggles/transforms,
/// and mutates `ioSettings` in place whenever the user interacts with the floating menu.
void SBOverlayPollAndSync(FFHUDSettings *ioSettings,
                          BOOL gameAttached,
                          BOOL inMatch,
                          int32_t enemyCount,
                          NSString *statusSummary,
                          SBLiveHUDState * _Nullable outState);

/// Returns YES while user is dragging the icon/menu or has the menu open (used for 60 FPS scheduling).
BOOL SBOverlayIsInteracting(void);

/// Sets screen orientation override mode (Auto / LandscapeLeft / LandscapeRight / Portrait).
void SBOverlaySetOrientationMode(SBOrientationMode mode);

/// Shows or hides the direct diagnostic test badge on `overlayWin`.
void SBOverlaySetTestOverlay(BOOL enabled);

/// Reads live SpringBoard overlay window/imageView/slot state directly from SpringBoard RAM.
NSString *SBOverlayReadbackDiagnostics(void);

/// Resets local handle state (used on respring or termination).
void SBOverlayResetState(void);

NS_ASSUME_NONNULL_END
