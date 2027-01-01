#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "ff_scene_reader.h"

NS_ASSUME_NONNULL_BEGIN

#define HUD_MAX_ESP_ENEMIES 12
#define HUD_MAX_SKEL_SEGS   60

typedef struct {
    BOOL showBox;       // visible on screen and boxes enabled
    uint64_t playerPtr;
    CGRect boxOuterFrame;
    CGRect boxInnerFrame;
    CGRect hpTrackFrame;
    CGRect hpFillFrame;
    int32_t hpBand;     // 0 = green (>75%), 1 = orange (50-75%), 2 = yellow (25-50%), 3 = red (<25%)
    int32_t distMetersRounded;
    CGPoint namePos;
    CGPoint distPos;
    BOOL showTracer;
    double tracerLen;
    double tracerCos;
    double tracerSin;
    CGPoint tracerMid;
    char name[32];
    char distStr[16];
} HUDVectorEnemy;

typedef struct {
    double len;
    double cosA;
    double sinA;
    CGPoint mid;
    BOOL occluded;
} HUDVectorSkelSeg;

typedef struct {
    BOOL hasDrawable;
    NSInteger uiOrientation; // 1 = Portrait, 3 = LandscapeLeft, 4 = LandscapeRight
    CGSize logicalSize;
    CGFloat screenScale;
    BOOL showFov;
    BOOL fovLocked;
    CGFloat fovRadius;
    CGRect fovFrame;
    BOOL showHeader;
    int32_t totalEnemies;
    CGPoint headerPos;
    char headerText[32];
    BOOL showBoxesGroup;
    BOOL showHPGroup;
    BOOL showNamesGroup;
    BOOL showDistsGroup;
    BOOL showTracersGroup;
    BOOL showSkelGroup;
    int32_t enemyCount;
    HUDVectorEnemy enemies[HUD_MAX_ESP_ENEMIES];
    int32_t skelSegCount;
    HUDVectorSkelSeg skelSegs[HUD_MAX_SKEL_SEGS];
} HUDVectorFrame;

/// Builds a pure GPU vector geometry frame snapshot from `scene` for SpringBoard's
/// native 3x Retina CALayer/CATextLayer renderer (zero bitmap / zero PNG encoding).
void HUDBuildVectorFrame(const FFSceneSnapshot * _Nullable scene,
                         const FFHUDSettings * _Nullable settings,
                         CGSize portraitPts,
                         CGFloat screenScale,
                         NSInteger uiOrientation,
                         HUDVectorFrame *outFrame);

NS_ASSUME_NONNULL_END
