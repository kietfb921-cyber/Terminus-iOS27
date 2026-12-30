#import "sb_overlay_bridge.h"
#import "hud_renderer.h"
#import "ff_proc_mem.h"
#import "demo_target.h"
#import "krw_private.h"
#import "bulk_session_lease.h"
#import "rc_compat.h"
#import "remotecall.h"
#import "duo_milestone.h"

#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

static const size_t kSBFrameCapacity = 512 * 1024; // 512 KB per ping-pong PNG slot

// Layout inside SpringBoard's 4KB shared control block (`gSB.ctrlVA`)
enum {
    kSBCtrlActiveDataPtr   = 0x000, // uint64_t (NSMutableData *)
    kSBCtrlLen0            = 0x008, // uint64_t
    kSBCtrlLen1            = 0x010, // uint64_t
    kSBCtrlScratchImgPtr   = 0x018, // uint64_t (UIImage *)
    kSBCtrlMenuHidden      = 0x020, // uint8_t BOOL
    kSBCtrlIconHidden      = 0x024, // uint8_t BOOL
    kSBCtrlOverlayHidden   = 0x028, // uint8_t BOOL
    kSBCtrlEventCount      = 0x030, // uint64_t
    kSBCtrlLastEventBtn    = 0x038, // uint64_t (UIButton *)
    kSBCtrlSliderFOV       = 0x040, // float
    kSBCtrlDeviceOri       = 0x048, // int64_t
    kSBCtrlOverlayRotNum   = 0x050, // NSNumber *
    kSBCtrlOverlayWidthNum = 0x058, // NSNumber *
    kSBCtrlOverlayHgtNum   = 0x060, // NSNumber *
    kSBCtrlIconPosXNum     = 0x068, // NSNumber *
    kSBCtrlIconPosYNum     = 0x070, // NSNumber *
    kSBCtrlIconRotNum      = 0x078, // NSNumber *
    kSBCtrlMenuRotNum      = 0x080, // NSNumber *
    kSBCtrlScratchStatStr  = 0x088, // NSString *
    kSBCtrlScratchFovStr   = 0x090, // NSString *
    kSBCtrlBadgeStrBase    = 0x0B0, // 8 x uint64_t (NSString *)
    kSBCtrlBadgeColorBase  = 0x0F0, // 8 x uint64_t (UIColor *)
    kSBCtrlPosColorBase    = 0x130, // 4 x uint64_t (UIColor *)
    kSBCtrlOriColorBase    = 0x150, // 3 x uint64_t (UIColor *)
    kSBCtrlStatusCStr      = 0x200, // char[128]
    kSBCtrlFovCStr         = 0x280, // char[64]
    kSBCtrlTempCStr        = 0x300, // char[256]
};

static struct {
    BOOL started;
    FFTargetProcessInfo target;

    CGSize portraitBounds;
    uint64_t ctrlVA;
    uint64_t frameDataObj[2];
    uint64_t frameBytesVA[2];
    int writeSlot;

    uint64_t iconBtnVA;
    uint64_t closeBtnVA;
    uint64_t toggleBtnVA[8];
    uint64_t posBtnVA[4];
    uint64_t oriBtnVA[3];

    uint64_t onStrVA;
    uint64_t offStrVA;
    uint64_t greenColorVA;
    uint64_t mutedColorVA;
    uint64_t pillActiveBgVA;
    uint64_t pillDimBgVA;

    uint64_t numZeroVA;
    uint64_t numPos90VA;
    uint64_t numNeg90VA;
    uint64_t numPortWVA;
    uint64_t numPortHVA;
    uint64_t iconPosXVA[3][4]; // [0:Port, 1:LandLeft, 2:LandRight][0..3]
    uint64_t iconPosYVA[3][4];

    uint64_t blankPngLen;
    uint8_t blankPngBytes[128];

    uint64_t lastHandledEventCount;
    BOOL menuOpen;
    SBIconPreset iconPreset;
    SBOrientationMode orientationMode;
    NSInteger lastAppliedOri; // 1=Port, 3=LandLeft, 4=LandRight
    SBIconPreset lastAppliedPreset;
    float lastObservedSliderFOV;
    BOOL sliderInitialized;
    float lastDisplayedFOV;
    FFHUDSettings lastSyncedSettings;
    BOOL hasSyncedSettings;
} gSB;

static NSString *gSBLastStatusStr = nil;

#pragma mark - PNG Helpers

static NSData *SBBuildMinimalTransparentPNG(void) {
    static const uint8_t px[4] = {0, 0, 0, 0};
    return HUDEncodeRGBAPixelsToPNG(px, 1, 1, 4);
}

static NSData *SBBuildSolidColorPNG(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    uint8_t rgba[4] = {
        (uint8_t)lrint(fmax(0.0, fmin(1.0, r)) * 255.0),
        (uint8_t)lrint(fmax(0.0, fmin(1.0, g)) * 255.0),
        (uint8_t)lrint(fmax(0.0, fmin(1.0, b)) * 255.0),
        (uint8_t)lrint(fmax(0.0, fmin(1.0, a)) * 255.0),
    };
    return HUDEncodeRGBAPixelsToPNG(rgba, 1, 1, 4);
}

static NSData *SBBuildOrbIconPNG(uint32_t sizePx) {
    size_t bpr = (size_t)sizePx * 4;
    void *pixels = calloc(1, bpr * sizePx);
    if (!pixels) return nil;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(
        pixels, sizePx, sizePx, 8, bpr, cs,
        (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) {
        free(pixels);
        return nil;
    }

    CGFloat w = (CGFloat)sizePx;
    CGFloat mid = w * 0.5;

    CGColorSpaceRef gcs = CGColorSpaceCreateDeviceRGB();
    CGFloat locs[2] = {0.0, 1.0};
    CGFloat comps[8] = {
        0.10, 0.14, 0.24, 0.96,
        0.04, 0.05, 0.09, 0.98
    };
    CGGradientRef grad = CGGradientCreateWithColorComponents(gcs, comps, locs, 2);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(4, 4, w - 8, w - 8));
    CGContextClip(ctx);
    CGContextDrawRadialGradient(ctx, grad, CGPointMake(mid, mid * 0.72), 4,
                                CGPointMake(mid, mid), w * 0.5, kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(ctx);
    CGGradientRelease(grad);
    CGColorSpaceRelease(gcs);

    CGContextSetRGBStrokeColor(ctx, 0.22, 0.84, 1.0, 0.96);
    CGContextSetLineWidth(ctx, w * 0.048);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(5, 5, w - 10, w - 10));

    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.96);
    CGContextSetLineWidth(ctx, w * 0.058);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);

    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, mid - w * 0.20, mid - w * 0.18);
    CGContextAddLineToPoint(ctx, mid, mid + w * 0.22);
    CGContextAddLineToPoint(ctx, mid + w * 0.20, mid - w * 0.18);
    CGContextMoveToPoint(ctx, mid - w * 0.12, mid - w * 0.04);
    CGContextAddLineToPoint(ctx, mid + w * 0.12, mid - w * 0.04);
    CGContextStrokePath(ctx);

    CGContextSetRGBFillColor(ctx, 0.24, 0.90, 1.0, 1.0);
    CGFloat dr = w * 0.055;
    CGContextFillEllipseInRect(ctx, CGRectMake(mid - dr, mid - w * 0.25 - dr, dr * 2, dr * 2));

    CGContextRelease(ctx);
    NSData *png = HUDEncodeRGBAPixelsToPNG((const uint8_t *)pixels, sizePx, sizePx, bpr);
    free(pixels);
    return png;
}

#pragma mark - Remote Setup Helpers

static uint64_t SBAlloc(const RCSpringBoardSessionOps *ops, size_t bytes, NSError **error) {
    uint64_t callocFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "calloc");
    if (!callocFn) return 0;
    uint64_t args[2] = {1, (uint64_t)bytes};
    uint64_t out = 0;
    if (!ops->callFn(ops->ctx, callocFn, 2, args, &out, error)) return 0;
    return out;
}

static uint64_t SBMakeStr(const RCSpringBoardSessionOps *ops,
                          uint64_t strCls,
                          const char *utf8,
                          NSError **error) {
    if (!utf8) utf8 = "";
    size_t len = strnlen(utf8, 250);
    char buf[256] = {0};
    memcpy(buf, utf8, len);
    buf[len] = '\0';
    if (!FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTempCStr, buf, len + 1)) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.SB" code:20
                                            userInfo:@{NSLocalizedDescriptionKey: @"Failed writing remote C string"}];
        return 0;
    }
    uint64_t obj = 0;
    if (!ops->sendMsg(ops->ctx, strCls, "stringWithUTF8String:", 1,
                      gSB.ctrlVA + kSBCtrlTempCStr, 0, 0, 0, &obj, error)) {
        return 0;
    }
    return obj;
}

static uint64_t SBMakeNum(const RCSpringBoardSessionOps *ops,
                          uint64_t fmt,
                          uint64_t strCls,
                          double val,
                          NSError **error) {
    char buf[64];
    snprintf(buf, sizeof(buf), "%.6f", val);
    uint64_t s = SBMakeStr(ops, strCls, buf, error);
    if (!s) return 0;
    uint64_t num = 0;
    if (!ops->sendMsg(ops->ctx, fmt, "numberFromString:", 1, s, 0, 0, 0, &num, error)) return 0;
    return num;
}

static uint64_t SBMakeUIImageFromPNG(const RCSpringBoardSessionOps *ops,
                                     uint64_t dataCls,
                                     uint64_t imgCls,
                                     NSData *png,
                                     NSError **error) {
    if (!png || png.length == 0) return 0;
    uint64_t bufVA = SBAlloc(ops, png.length, error);
    if (!bufVA) return 0;
    if (!FFProcMemWriteForTarget(&gSB.target, bufVA, png.bytes, png.length)) return 0;
    uint64_t nsData = 0;
    if (!ops->sendMsg(ops->ctx, dataCls, "dataWithBytesNoCopy:length:freeWhenDone:", 3,
                      bufVA, png.length, 0, 0, &nsData, error) || !nsData) return 0;
    uint64_t img = 0;
    if (!ops->sendMsg(ops->ctx, imgCls, "imageWithData:", 1, nsData, 0, 0, 0, &img, error)) return 0;
    return img;
}

static uint64_t SBMakePatternColor(const RCSpringBoardSessionOps *ops,
                                   uint64_t dataCls,
                                   uint64_t imgCls,
                                   uint64_t colorCls,
                                   CGFloat r, CGFloat g, CGFloat b, CGFloat a,
                                   NSError **error) {
    NSData *png = SBBuildSolidColorPNG(r, g, b, a);
    uint64_t img = SBMakeUIImageFromPNG(ops, dataCls, imgCls, png, error);
    if (!img) return 0;
    uint64_t col = 0;
    if (!ops->sendMsg(ops->ctx, colorCls, "colorWithPatternImage:", 1, img, 0, 0, 0, &col, error)) return 0;
    return col;
}

static BOOL SBSetLayerBoundsAndPos(const RCSpringBoardSessionOps *ops,
                                   uint64_t viewObj,
                                   uint64_t fmt,
                                   uint64_t strCls,
                                   double cx, double cy, double w, double h,
                                   NSError **error) {
    uint64_t layer = 0;
    if (!ops->sendMsg(ops->ctx, viewObj, "layer", 0, 0, 0, 0, 0, &layer, error) || !layer) return NO;

    uint64_t kW = SBMakeStr(ops, strCls, "bounds.size.width", error);
    uint64_t kH = SBMakeStr(ops, strCls, "bounds.size.height", error);
    uint64_t kX = SBMakeStr(ops, strCls, "position.x", error);
    uint64_t kY = SBMakeStr(ops, strCls, "position.y", error);
    uint64_t nW = SBMakeNum(ops, fmt, strCls, w, error);
    uint64_t nH = SBMakeNum(ops, fmt, strCls, h, error);
    uint64_t nX = SBMakeNum(ops, fmt, strCls, cx, error);
    uint64_t nY = SBMakeNum(ops, fmt, strCls, cy, error);
    if (!kW || !kH || !kX || !kY || !nW || !nH || !nX || !nY) return NO;

    if (!ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nW, kW, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nH, kH, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nX, kX, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nY, kY, 0, 0, NULL, error)) {
        return NO;
    }
    ops->sendMsg(ops->ctx, viewObj, "setNeedsLayout", 0, 0, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, viewObj, "layoutIfNeeded", 0, 0, 0, 0, 0, NULL, error);
    return YES;
}

static BOOL SBSetViewCornerAndBorder(const RCSpringBoardSessionOps *ops,
                                     uint64_t viewObj,
                                     uint64_t fmt,
                                     uint64_t strCls,
                                     double cornerRadius,
                                     double borderWidth,
                                     uint64_t borderCGColor,
                                     NSError **error) {
    uint64_t layer = 0;
    if (!ops->sendMsg(ops->ctx, viewObj, "layer", 0, 0, 0, 0, 0, &layer, error) || !layer) return NO;
    uint64_t kR = SBMakeStr(ops, strCls, "cornerRadius", error);
    uint64_t nR = SBMakeNum(ops, fmt, strCls, cornerRadius, error);
    if (kR && nR) {
        ops->sendMsg(ops->ctx, layer, "setValue:forKey:", 2, nR, kR, 0, 0, NULL, error);
    }
    if (borderWidth > 0.0 && borderCGColor) {
        uint64_t kBW = SBMakeStr(ops, strCls, "borderWidth", error);
        uint64_t nBW = SBMakeNum(ops, fmt, strCls, borderWidth, error);
        if (kBW && nBW) {
            ops->sendMsg(ops->ctx, layer, "setValue:forKey:", 2, nBW, kBW, 0, 0, NULL, error);
        }
        ops->sendMsg(ops->ctx, layer, "setBorderColor:", 1, borderCGColor, 0, 0, 0, NULL, error);
    }
    ops->sendMsg(ops->ctx, viewObj, "setClipsToBounds:", 1, 1, 0, 0, 0, NULL, error);
    return YES;
}

static uint64_t SBCreateInv(const RCSpringBoardSessionOps *ops,
                            uint64_t invCls,
                            uint64_t target,
                            const char *selName,
                            uint64_t keepAlive,
                            NSError **error) {
    uint64_t selPtr = ops->sel(ops->ctx, selName);
    if (!selPtr) return 0;
    uint64_t sig = 0;
    if (!ops->sendMsg(ops->ctx, target, "methodSignatureForSelector:", 1, selPtr, 0, 0, 0, &sig, error) || !sig) {
        return 0;
    }
    uint64_t inv = 0;
    if (!ops->sendMsg(ops->ctx, invCls, "invocationWithMethodSignature:", 1, sig, 0, 0, 0, &inv, error) || !inv) {
        return 0;
    }
    if (!ops->sendMsg(ops->ctx, inv, "setTarget:", 1, target, 0, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, inv, "setSelector:", 1, selPtr, 0, 0, 0, NULL, error)) {
        return 0;
    }
    if (keepAlive) {
        ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, inv, 0, 0, 0, NULL, error);
    }
    return inv;
}

static BOOL SBAppendSlotArgSetter(const RCSpringBoardSessionOps *ops,
                                  uint64_t invCls,
                                  uint64_t tickOps,
                                  uint64_t keepAlive,
                                  uint64_t target,
                                  const char *selName,
                                  uint64_t slotVA,
                                  NSInteger argIndex,
                                  NSError **error) {
    uint64_t invMain = SBCreateInv(ops, invCls, target, selName, keepAlive, error);
    if (!invMain) return NO;
    uint64_t invBind = SBCreateInv(ops, invCls, invMain, "setArgument:atIndex:", keepAlive, error);
    if (!invBind) return NO;

    uint64_t slotBoxVA = SBAlloc(ops, 8, error);
    uint64_t idxBoxVA  = SBAlloc(ops, 8, error);
    if (!slotBoxVA || !idxBoxVA) return NO;
    uint64_t idxVal = (uint64_t)argIndex;
    FFProcMemWriteForTarget(&gSB.target, slotBoxVA, &slotVA, sizeof(slotVA));
    FFProcMemWriteForTarget(&gSB.target, idxBoxVA, &idxVal, sizeof(idxVal));

    if (!ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, slotBoxVA, 2, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, idxBoxVA, 3, 0, 0, NULL, error)) {
        return NO;
    }
    if (!ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invBind, 0, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invMain, 0, 0, 0, NULL, error)) {
        return NO;
    }
    return YES;
}

static BOOL SBAppendGetterToSlot(const RCSpringBoardSessionOps *ops,
                                 uint64_t invCls,
                                 uint64_t tickOps,
                                 uint64_t keepAlive,
                                 uint64_t target,
                                 const char *selName,
                                 uint64_t outSlotVA,
                                 NSError **error) {
    uint64_t invGet = SBCreateInv(ops, invCls, target, selName, keepAlive, error);
    if (!invGet) return NO;
    uint64_t invRet = SBCreateInv(ops, invCls, invGet, "getReturnValue:", keepAlive, error);
    if (!invRet) return NO;
    uint64_t outBoxVA = SBAlloc(ops, 8, error);
    if (!outBoxVA) return NO;
    FFProcMemWriteForTarget(&gSB.target, outBoxVA, &outSlotVA, sizeof(outSlotVA));
    if (!ops->sendMsg(ops->ctx, invRet, "setArgument:atIndex:", 2, outBoxVA, 2, 0, 0, NULL, error)) return NO;
    if (!ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invGet, 0, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invRet, 0, 0, 0, NULL, error)) {
        return NO;
    }
    return YES;
}

static BOOL SBAppendLayerKeyPathUpdater(const RCSpringBoardSessionOps *ops,
                                        uint64_t invCls,
                                        uint64_t tickOps,
                                        uint64_t keepAlive,
                                        uint64_t layer,
                                        uint64_t slotPtrVA,
                                        uint64_t keyPathStr,
                                        NSError **error) {
    uint64_t inv = SBCreateInv(ops, invCls, layer, "setValue:forKeyPath:", keepAlive, error);
    if (!inv) return NO;
    uint64_t kpBoxVA = SBAlloc(ops, 8, error);
    if (!kpBoxVA) return NO;
    FFProcMemWriteForTarget(&gSB.target, kpBoxVA, &keyPathStr, sizeof(keyPathStr));
    if (!ops->sendMsg(ops->ctx, inv, "setArgument:atIndex:", 2, kpBoxVA, 3, 0, 0, NULL, error)) return NO;

    uint64_t invBind = SBCreateInv(ops, invCls, inv, "setArgument:atIndex:", keepAlive, error);
    if (!invBind) return NO;
    uint64_t slotBoxVA = SBAlloc(ops, 8, error);
    uint64_t idxBoxVA  = SBAlloc(ops, 8, error);
    if (!slotBoxVA || !idxBoxVA) return NO;
    uint64_t idx2 = 2;
    FFProcMemWriteForTarget(&gSB.target, slotBoxVA, &slotPtrVA, sizeof(slotPtrVA));
    FFProcMemWriteForTarget(&gSB.target, idxBoxVA, &idx2, sizeof(idx2));
    if (!ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, slotBoxVA, 2, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, idxBoxVA, 3, 0, 0, NULL, error)) {
        return NO;
    }
    if (!ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invBind, 0, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, inv, 0, 0, 0, NULL, error)) {
        return NO;
    }
    return YES;
}

#pragma mark - Orientation Coordinate Helpers

static void SBPortraitPointFromLogical(int oriIdx, CGFloat lx, CGFloat ly, CGFloat *outPX, CGFloat *outPY) {
    CGFloat wP = gSB.portraitBounds.width;
    CGFloat hP = gSB.portraitBounds.height;
    if (oriIdx == 1) {
        // LandscapeLeft (+pi/2)
        CGFloat dx = lx - hP * 0.5;
        CGFloat dy = ly - wP * 0.5;
        *outPX = wP * 0.5 - dy;
        *outPY = hP * 0.5 + dx;
    } else if (oriIdx == 2) {
        // LandscapeRight (-pi/2)
        CGFloat dx = lx - hP * 0.5;
        CGFloat dy = ly - wP * 0.5;
        *outPX = wP * 0.5 + dy;
        *outPY = hP * 0.5 - dx;
    } else {
        *outPX = lx;
        *outPY = ly;
    }
}

#pragma mark - Main Remote Setup Sequence

static BOOL SBRunSetupInSpringBoard(const RCSpringBoardSessionOps *ops,
                                    FFHUDSettings initialSettings,
                                    void (^logger)(NSString *line),
                                    NSError **error) {
    #define SB_LOG(fmt, ...) do { if (logger) logger([NSString stringWithFormat:fmt, ##__VA_ARGS__]); } while (0)

    uint64_t appCls    = ops->nsClass(ops->ctx, "UIApplication", error);
    uint64_t winCls    = ops->nsClass(ops->ctx, "UIWindow", error);
    uint64_t wsCls     = ops->nsClass(ops->ctx, "UIWindowScene", error);
    uint64_t viewCls   = ops->nsClass(ops->ctx, "UIView", error);
    uint64_t ivCls     = ops->nsClass(ops->ctx, "UIImageView", error);
    uint64_t btnCls    = ops->nsClass(ops->ctx, "UIButton", error);
    uint64_t lblCls    = ops->nsClass(ops->ctx, "UILabel", error);
    uint64_t sliderCls = ops->nsClass(ops->ctx, "UISlider", error);
    uint64_t blurCls   = ops->nsClass(ops->ctx, "UIBlurEffect", error);
    uint64_t effCls    = ops->nsClass(ops->ctx, "UIVisualEffectView", error);
    uint64_t colorCls  = ops->nsClass(ops->ctx, "UIColor", error);
    uint64_t fontCls   = ops->nsClass(ops->ctx, "UIFont", error);
    uint64_t imgCls    = ops->nsClass(ops->ctx, "UIImage", error);
    uint64_t dataCls   = ops->nsClass(ops->ctx, "NSData", error);
    uint64_t mdataCls  = ops->nsClass(ops->ctx, "NSMutableData", error);
    uint64_t marrCls   = ops->nsClass(ops->ctx, "NSMutableArray", error);
    uint64_t strCls    = ops->nsClass(ops->ctx, "NSString", error);
    uint64_t fmtCls    = ops->nsClass(ops->ctx, "NSNumberFormatter", error);
    uint64_t locCls    = ops->nsClass(ops->ctx, "NSLocale", error);
    uint64_t invCls    = ops->nsClass(ops->ctx, "NSInvocation", error);
    uint64_t timerCls  = ops->nsClass(ops->ctx, "NSTimer", error);
    uint64_t devCls    = ops->nsClass(ops->ctx, "UIDevice", error);
    if (!appCls || !winCls || !viewCls || !ivCls || !btnCls || !lblCls || !sliderCls ||
        !blurCls || !effCls || !colorCls || !fontCls || !imgCls || !dataCls || !mdataCls ||
        !marrCls || !strCls || !fmtCls || !locCls || !invCls || !timerCls || !devCls) {
        return NO;
    }

    // 1. Control page & retained object array
    gSB.ctrlVA = SBAlloc(ops, 4096, error);
    if (!gSB.ctrlVA) return NO;

    uint64_t keepAlive = 0, tickOps = 0, eventQueue = 0;
    if (!ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &keepAlive, error) || !keepAlive ||
        !ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &tickOps, error) || !tickOps ||
        !ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &eventQueue, error) || !eventQueue) {
        return NO;
    }
    ops->sendMsg(ops->ctx, keepAlive, "retain", 0, 0, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, tickOps, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, eventQueue, 0, 0, 0, NULL, error);

    // 2. Find active SpringBoard UIWindowScene
    uint64_t app = 0, scenesSet = 0, scenes = 0, windowScene = 0;
    ops->sendMsg(ops->ctx, appCls, "sharedApplication", 0, 0, 0, 0, 0, &app, error);
    if (app) {
        ops->sendMsg(ops->ctx, app, "connectedScenes", 0, 0, 0, 0, 0, &scenesSet, error);
        if (scenesSet) ops->sendMsg(ops->ctx, scenesSet, "allObjects", 0, 0, 0, 0, 0, &scenes, error);
        uint64_t cnt = 0;
        if (scenes) ops->sendMsg(ops->ctx, scenes, "count", 0, 0, 0, 0, 0, &cnt, error);
        for (uint64_t i = 0; i < cnt && i < 16; ++i) {
            uint64_t sc = 0;
            ops->sendMsg(ops->ctx, scenes, "objectAtIndex:", 1, i, 0, 0, 0, &sc, error);
            if (!sc) continue;
            if (wsCls) {
                uint64_t isWS = 0;
                ops->sendMsg(ops->ctx, sc, "isKindOfClass:", 1, wsCls, 0, 0, 0, &isWS, error);
                if ((isWS & 0xff) == 0) continue;
            }
            windowScene = sc;
            break;
        }
    }
    if (!windowScene && app) {
        uint64_t wins = 0, host = 0;
        ops->sendMsg(ops->ctx, app, "windows", 0, 0, 0, 0, 0, &wins, error);
        if (wins) ops->sendMsg(ops->ctx, wins, "firstObject", 0, 0, 0, 0, 0, &host, error);
        if (host) ops->sendMsg(ops->ctx, host, "windowScene", 0, 0, 0, 0, 0, &windowScene, error);
    }
    if (!windowScene) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.SB" code:21
                                            userInfo:@{NSLocalizedDescriptionKey: @"No active UIWindowScene in SpringBoard"}];
        return NO;
    }

    // 3. Number formatter (POSIX decimal)
    uint64_t fmt = 0;
    if (!ops->sendMsg(ops->ctx, fmtCls, "new", 0, 0, 0, 0, 0, &fmt, error) || !fmt) return NO;
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, fmt, 0, 0, 0, NULL, error);
    uint64_t locId = SBMakeStr(ops, strCls, "en_US_POSIX", error);
    uint64_t posixLoc = 0;
    if (locId && ops->sendMsg(ops->ctx, locCls, "localeWithLocaleIdentifier:", 1, locId, 0, 0, 0, &posixLoc, error) && posixLoc) {
        ops->sendMsg(ops->ctx, fmt, "setLocale:", 1, posixLoc, 0, 0, 0, NULL, error);
    }

    // 4. Colors, strings, fonts
    uint64_t clearCol = 0, whiteCol = 0, cyanCol = 0, greenCol = 0, grayCol = 0;
    ops->sendMsg(ops->ctx, colorCls, "clearColor", 0, 0, 0, 0, 0, &clearCol, error);
    ops->sendMsg(ops->ctx, colorCls, "whiteColor", 0, 0, 0, 0, 0, &whiteCol, error);
    ops->sendMsg(ops->ctx, colorCls, "systemCyanColor", 0, 0, 0, 0, 0, &cyanCol, error);
    ops->sendMsg(ops->ctx, colorCls, "systemGreenColor", 0, 0, 0, 0, 0, &greenCol, error);
    ops->sendMsg(ops->ctx, colorCls, "systemGrayColor", 0, 0, 0, 0, 0, &grayCol, error);

    uint64_t cardBg    = SBMakePatternColor(ops, dataCls, imgCls, colorCls, 0.06, 0.08, 0.13, 0.88, error);
    uint64_t rowBgCol  = SBMakePatternColor(ops, dataCls, imgCls, colorCls, 0.14, 0.17, 0.25, 0.82, error);
    uint64_t borderCol = SBMakePatternColor(ops, dataCls, imgCls, colorCls, 0.22, 0.82, 1.00, 0.55, error);
    uint64_t pillOnBg  = SBMakePatternColor(ops, dataCls, imgCls, colorCls, 0.12, 0.45, 0.62, 0.92, error);
    uint64_t pillOffBg = SBMakePatternColor(ops, dataCls, imgCls, colorCls, 0.17, 0.19, 0.25, 0.86, error);
    uint64_t closeBg   = SBMakePatternColor(ops, dataCls, imgCls, colorCls, 0.78, 0.18, 0.26, 0.92, error);
    uint64_t borderCG  = 0;
    if (borderCol) ops->sendMsg(ops->ctx, borderCol, "CGColor", 0, 0, 0, 0, 0, &borderCG, error);

    gSB.greenColorVA   = greenCol;
    gSB.mutedColorVA   = grayCol;
    gSB.pillActiveBgVA = pillOnBg ?: cyanCol;
    gSB.pillDimBgVA    = pillOffBg ?: grayCol;
    gSB.onStrVA        = SBMakeStr(ops, strCls, "BẬT", error);
    gSB.offStrVA       = SBMakeStr(ops, strCls, "TẮT", error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, cardBg ?: clearCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, rowBgCol ?: clearCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.pillActiveBgVA, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.pillDimBgVA, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, closeBg ?: grayCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.onStrVA, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.offStrVA, 0, 0, 0, NULL, error);

    uint64_t fontTitle = 0, fontSmall = 0, fontTiny = 0;
    uint64_t sHead = SBMakeStr(ops, strCls, UIFontTextStyleHeadline.UTF8String, error);
    uint64_t sCap  = SBMakeStr(ops, strCls, UIFontTextStyleCaption1.UTF8String, error);
    uint64_t sCap2 = SBMakeStr(ops, strCls, UIFontTextStyleCaption2.UTF8String, error);
    ops->sendMsg(ops->ctx, fontCls, "preferredFontForTextStyle:", 1, sHead, 0, 0, 0, &fontTitle, error);
    ops->sendMsg(ops->ctx, fontCls, "preferredFontForTextStyle:", 1, sCap,  0, 0, 0, &fontSmall, error);
    ops->sendMsg(ops->ctx, fontCls, "preferredFontForTextStyle:", 1, sCap2, 0, 0, 0, &fontTiny, error);

    // 5. Pre-allocate orientation transform & preset position NSNumbers
    CGFloat portW = gSB.portraitBounds.width;
    CGFloat portH = gSB.portraitBounds.height;
    gSB.numZeroVA  = SBMakeNum(ops, fmt, strCls, 0.0, error);
    gSB.numPos90VA = SBMakeNum(ops, fmt, strCls, M_PI_2, error);
    gSB.numNeg90VA = SBMakeNum(ops, fmt, strCls, -M_PI_2, error);
    gSB.numPortWVA = SBMakeNum(ops, fmt, strCls, portW, error);
    gSB.numPortHVA = SBMakeNum(ops, fmt, strCls, portH, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.numZeroVA, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.numPos90VA, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.numNeg90VA, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.numPortWVA, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.numPortHVA, 0, 0, 0, NULL, error);

    for (int oi = 0; oi < 3; ++oi) {
        CGFloat logW = (oi == 0) ? portW : portH;
        CGFloat logH = (oi == 0) ? portH : portW;
        CGFloat lx[4] = {46.0, logW - 46.0, 44.0, logW - 44.0};
        CGFloat ly[4] = {
            (oi == 0) ? 120.0 : 52.0,
            (oi == 0) ? 120.0 : 52.0,
            logH * 0.45,
            logH * 0.45
        };
        for (int pi = 0; pi < 4; ++pi) {
            CGFloat px = 0, py = 0;
            SBPortraitPointFromLogical(oi, lx[pi], ly[pi], &px, &py);
            gSB.iconPosXVA[oi][pi] = SBMakeNum(ops, fmt, strCls, px, error);
            gSB.iconPosYVA[oi][pi] = SBMakeNum(ops, fmt, strCls, py, error);
            ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.iconPosXVA[oi][pi], 0, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, gSB.iconPosYVA[oi][pi], 0, 0, 0, NULL, error);
        }
    }

    if (ops->phasePause && !ops->phasePause(ops->ctx, @"astra-phase-1", error)) return NO;

    // 6. Double-buffered NSMutableData PNG slots
    NSData *blankPNG = SBBuildMinimalTransparentPNG();
    gSB.blankPngLen = blankPNG.length <= sizeof(gSB.blankPngBytes) ? blankPNG.length : 0;
    if (gSB.blankPngLen > 0) memcpy(gSB.blankPngBytes, blankPNG.bytes, gSB.blankPngLen);

    for (int i = 0; i < 2; ++i) {
        uint64_t mdata = 0, ptr = 0;
        if (!ops->sendMsg(ops->ctx, mdataCls, "dataWithLength:", 1, kSBFrameCapacity, 0, 0, 0, &mdata, error) || !mdata) {
            return NO;
        }
        ops->sendMsg(ops->ctx, mdata, "setLength:", 1, blankPNG.length, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, mdata, "mutableBytes", 0, 0, 0, 0, 0, &ptr, error);
        if (!ptr) return NO;
        FFProcMemWriteForTarget(&gSB.target, ptr, blankPNG.bytes, blankPNG.length);
        gSB.frameDataObj[i] = mdata;
        gSB.frameBytesVA[i] = ptr;
        ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, mdata, 0, 0, 0, NULL, error);
    }
    uint64_t bLen = blankPNG.length;
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveDataPtr, &gSB.frameDataObj[0], 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlLen0, &bLen, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlLen1, &bLen, 8);
    gSB.writeSlot = 1;

    // 7. Full-screen ESP Overlay UIWindow + UIImageView
    uint64_t overlayWin = 0, overlayIV = 0;
    if (!ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &overlayWin, error) || !overlayWin ||
        !ops->sendMsg(ops->ctx, overlayWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &overlayWin, error)) {
        return NO;
    }
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, overlayWin, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, overlayWin, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, overlayWin, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
    uint64_t nOverLvl = SBMakeNum(ops, fmt, strCls, 999998.0, error);
    uint64_t kWinLvl  = SBMakeStr(ops, strCls, "windowLevel", error);
    if (nOverLvl && kWinLvl) ops->sendMsg(ops->ctx, overlayWin, "setValue:forKey:", 2, nOverLvl, kWinLvl, 0, 0, NULL, error);

    ops->sendMsg(ops->ctx, ivCls, "new", 0, 0, 0, 0, 0, &overlayIV, error);
    ops->sendMsg(ops->ctx, overlayIV, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, overlayIV, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, overlayIV, fmt, strCls, portW * 0.5, portH * 0.5, portW, portH, error);
    ops->sendMsg(ops->ctx, overlayWin, "addSubview:", 1, overlayIV, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, overlayWin, "setHidden:", 1, 0, 0, 0, 0, NULL, error);

    // 8. 56x56 Floating Orb UIWindow
    uint64_t iconWin = 0, iconBlur = 0, iconBlurView = 0, iconIV = 0, iconBtn = 0;
    ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &iconWin, error);
    ops->sendMsg(ops->ctx, iconWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &iconWin, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, iconWin, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, iconWin, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, iconWin, "setUserInteractionEnabled:", 1, 1, 0, 0, 0, NULL, error);
    uint64_t nIconLvl = SBMakeNum(ops, fmt, strCls, 1000002.0, error);
    if (nIconLvl && kWinLvl) ops->sendMsg(ops->ctx, iconWin, "setValue:forKey:", 2, nIconLvl, kWinLvl, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, iconWin, fmt, strCls, 46.0, 120.0, 56.0, 56.0, error);
    SBSetViewCornerAndBorder(ops, iconWin, fmt, strCls, 28.0, 1.5, borderCG, error);

    ops->sendMsg(ops->ctx, blurCls, "effectWithStyle:", 1, (uint64_t)UIBlurEffectStyleDark, 0, 0, 0, &iconBlur, error);
    ops->sendMsg(ops->ctx, effCls, "alloc", 0, 0, 0, 0, 0, &iconBlurView, error);
    ops->sendMsg(ops->ctx, iconBlurView, "initWithEffect:", 1, iconBlur, 0, 0, 0, &iconBlurView, error);
    SBSetLayerBoundsAndPos(ops, iconBlurView, fmt, strCls, 28.0, 28.0, 56.0, 56.0, error);
    ops->sendMsg(ops->ctx, iconWin, "addSubview:", 1, iconBlurView, 0, 0, 0, NULL, error);

    NSData *orbPNG = SBBuildOrbIconPNG(168);
    uint64_t orbUIImg = SBMakeUIImageFromPNG(ops, dataCls, imgCls, orbPNG, error);
    ops->sendMsg(ops->ctx, ivCls, "new", 0, 0, 0, 0, 0, &iconIV, error);
    if (orbUIImg) ops->sendMsg(ops->ctx, iconIV, "setImage:", 1, orbUIImg, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, iconIV, fmt, strCls, 28.0, 28.0, 52.0, 52.0, error);
    ops->sendMsg(ops->ctx, iconWin, "addSubview:", 1, iconIV, 0, 0, 0, NULL, error);

    uint64_t addObjSel = ops->sel(ops->ctx, "addObject:");
    ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &iconBtn, error);
    SBSetLayerBoundsAndPos(ops, iconBtn, fmt, strCls, 28.0, 28.0, 56.0, 56.0, error);
    ops->sendMsg(ops->ctx, iconBtn, "addTarget:action:forControlEvents:", 3,
                 eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error);
    ops->sendMsg(ops->ctx, iconWin, "addSubview:", 1, iconBtn, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, iconWin, "setHidden:", 1, 0, 0, 0, 0, NULL, error);
    gSB.iconBtnVA = iconBtn;

    if (ops->phasePause && !ops->phasePause(ops->ctx, @"astra-phase-2", error)) return NO;

    // 9. Frosted Glass Interactive Menu UIWindow (356 x 334, fits Portrait & Landscape)
    const double menuW = 356.0;
    const double menuH = 334.0;
    uint64_t menuWin = 0, menuBlurView = 0;
    ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &menuWin, error);
    ops->sendMsg(ops->ctx, menuWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &menuWin, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, menuWin, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, menuWin, "setBackgroundColor:", 1, cardBg ?: clearCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, menuWin, "setUserInteractionEnabled:", 1, 1, 0, 0, 0, NULL, error);
    uint64_t nMenuLvl = SBMakeNum(ops, fmt, strCls, 1000004.0, error);
    if (nMenuLvl && kWinLvl) ops->sendMsg(ops->ctx, menuWin, "setValue:forKey:", 2, nMenuLvl, kWinLvl, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, menuWin, fmt, strCls, portW * 0.5, portH * 0.5, menuW, menuH, error);
    SBSetViewCornerAndBorder(ops, menuWin, fmt, strCls, 20.0, 1.2, borderCG, error);

    ops->sendMsg(ops->ctx, effCls, "alloc", 0, 0, 0, 0, 0, &menuBlurView, error);
    ops->sendMsg(ops->ctx, menuBlurView, "initWithEffect:", 1, iconBlur, 0, 0, 0, &menuBlurView, error);
    SBSetLayerBoundsAndPos(ops, menuBlurView, fmt, strCls, menuW * 0.5, menuH * 0.5, menuW, menuH, error);
    ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, menuBlurView, 0, 0, 0, NULL, error);

    // Header row: ASTRA HUD + live status + Close button
    uint64_t titleLbl = 0, statusLbl = 0, closeBtn = 0;
    ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &titleLbl, error);
    ops->sendMsg(ops->ctx, titleLbl, "setText:", 1, SBMakeStr(ops, strCls, "ASTRA HUD", error), 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, titleLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error);
    if (fontTitle) ops->sendMsg(ops->ctx, titleLbl, "setFont:", 1, fontTitle, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, titleLbl, fmt, strCls, 76.0, 20.0, 124.0, 22.0, error);
    ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, titleLbl, 0, 0, 0, NULL, error);

    ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &statusLbl, error);
    ops->sendMsg(ops->ctx, statusLbl, "setText:", 1, SBMakeStr(ops, strCls, "Chờ Free Fire VN...", error), 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, statusLbl, "setTextColor:", 1, cyanCol, 0, 0, 0, NULL, error);
    if (fontTiny) ops->sendMsg(ops->ctx, statusLbl, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, statusLbl, fmt, strCls, 148.0, 38.0, 268.0, 16.0, error);
    ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, statusLbl, 0, 0, 0, NULL, error);

    ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &closeBtn, error);
    ops->sendMsg(ops->ctx, closeBtn, "setBackgroundColor:", 1, closeBg ?: grayCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, closeBtn, "setTitle:forState:", 2, SBMakeStr(ops, strCls, "Đóng", error), 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, closeBtn, "setTitleColor:forState:", 2, whiteCol, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, closeBtn, fmt, strCls, menuW - 42.0, 24.0, 60.0, 26.0, error);
    SBSetViewCornerAndBorder(ops, closeBtn, fmt, strCls, 10.0, 0.0, 0, error);
    ops->sendMsg(ops->ctx, closeBtn, "addTarget:action:forControlEvents:", 3,
                 eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error);
    ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, closeBtn, 0, 0, 0, NULL, error);
    gSB.closeBtnVA = closeBtn;

    // 2x4 Toggle Grid (8 features)
    static const char *kRowLabels[8] = {
        "Bật ESP",
        "Đường Kẻ",
        "Khung 2D",
        "Thanh Máu",
        "Tên Player",
        "Khoảng Cách",
        "Xương (Skeleton)",
        "Cam Xa (FOV)",
    };
    BOOL initVals[8] = {
        initialSettings.espEnabled,
        initialSettings.showLine,
        initialSettings.showBox,
        initialSettings.showHP,
        initialSettings.showName,
        initialSettings.showDistance,
        initialSettings.showSkeleton,
        initialSettings.wideCamEnabled,
    };

    uint64_t badgeLblVA[8] = {0};
    for (int i = 0; i < 8; ++i) {
        int col = i % 2;
        int row = i / 2;
        double cx = col == 0 ? 94.0 : 262.0;
        double cy = 72.0 + row * 40.0;

        uint64_t rowCard = 0, nameLbl = 0, badgeLbl = 0, rowBtn = 0;
        ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &rowCard, error);
        ops->sendMsg(ops->ctx, rowCard, "setBackgroundColor:", 1, rowBgCol ?: clearCol, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, rowCard, fmt, strCls, cx, cy, 160.0, 34.0, error);
        SBSetViewCornerAndBorder(ops, rowCard, fmt, strCls, 10.0, 0.0, 0, error);
        ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, rowCard, 0, 0, 0, NULL, error);

        ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &nameLbl, error);
        ops->sendMsg(ops->ctx, nameLbl, "setText:", 1, SBMakeStr(ops, strCls, kRowLabels[i], error), 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, nameLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error);
        if (fontSmall) ops->sendMsg(ops->ctx, nameLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, nameLbl, fmt, strCls, 62.0, 17.0, 110.0, 20.0, error);
        ops->sendMsg(ops->ctx, rowCard, "addSubview:", 1, nameLbl, 0, 0, 0, NULL, error);

        ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &badgeLbl, error);
        ops->sendMsg(ops->ctx, badgeLbl, "setTextAlignment:", 1, 2, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, badgeLbl, "setText:", 1, initVals[i] ? gSB.onStrVA : gSB.offStrVA, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, badgeLbl, "setTextColor:", 1, initVals[i] ? greenCol : grayCol, 0, 0, 0, NULL, error);
        if (fontTiny) ops->sendMsg(ops->ctx, badgeLbl, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, badgeLbl, fmt, strCls, 134.0, 17.0, 38.0, 18.0, error);
        ops->sendMsg(ops->ctx, rowCard, "addSubview:", 1, badgeLbl, 0, 0, 0, NULL, error);
        badgeLblVA[i] = badgeLbl;

        ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &rowBtn, error);
        SBSetLayerBoundsAndPos(ops, rowBtn, fmt, strCls, 80.0, 17.0, 160.0, 34.0, error);
        ops->sendMsg(ops->ctx, rowBtn, "addTarget:action:forControlEvents:", 3,
                     eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error);
        ops->sendMsg(ops->ctx, rowCard, "addSubview:", 1, rowBtn, 0, 0, 0, NULL, error);
        gSB.toggleBtnVA[i] = rowBtn;

        uint64_t sPtr = initVals[i] ? gSB.onStrVA : gSB.offStrVA;
        uint64_t cPtr = initVals[i] ? gSB.greenColorVA : gSB.mutedColorVA;
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeStrBase + i * 8, &sPtr, 8);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeColorBase + i * 8, &cPtr, 8);

        if (i == 3 && ops->phasePause && !ops->phasePause(ops->ctx, @"astra-phase-3", error)) return NO;
    }

    // FOV Slider row (Wide Cam 50..115)
    uint64_t fovCard = 0, fovTitleLbl = 0, fovValLbl = 0, fovSlider = 0;
    ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &fovCard, error);
    ops->sendMsg(ops->ctx, fovCard, "setBackgroundColor:", 1, rowBgCol ?: clearCol, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, fovCard, fmt, strCls, menuW * 0.5, 240.0, menuW - 28.0, 52.0, error);
    SBSetViewCornerAndBorder(ops, fovCard, fmt, strCls, 12.0, 0.0, 0, error);
    ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, fovCard, 0, 0, 0, NULL, error);

    ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &fovTitleLbl, error);
    ops->sendMsg(ops->ctx, fovTitleLbl, "setText:", 1, SBMakeStr(ops, strCls, "Tầm Nhìn Cam Xa (50° - 115°)", error), 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovTitleLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error);
    if (fontSmall) ops->sendMsg(ops->ctx, fovTitleLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, fovTitleLbl, fmt, strCls, 114.0, 14.0, 206.0, 18.0, error);
    ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, fovTitleLbl, 0, 0, 0, NULL, error);

    char fovInitBuf[32];
    snprintf(fovInitBuf, sizeof(fovInitBuf), "FOV: %.0f°", initialSettings.wideCamFOV);
    ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &fovValLbl, error);
    ops->sendMsg(ops->ctx, fovValLbl, "setText:", 1, SBMakeStr(ops, strCls, fovInitBuf, error), 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovValLbl, "setTextAlignment:", 1, 2, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovValLbl, "setTextColor:", 1, cyanCol, 0, 0, 0, NULL, error);
    if (fontSmall) ops->sendMsg(ops->ctx, fovValLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, fovValLbl, fmt, strCls, 276.0, 14.0, 84.0, 18.0, error);
    ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, fovValLbl, 0, 0, 0, NULL, error);

    ops->sendMsg(ops->ctx, sliderCls, "new", 0, 0, 0, 0, 0, &fovSlider, error);
    ops->sendMsg(ops->ctx, fovSlider, "setMinimumTrackTintColor:", 1, cyanCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovSlider, "setContinuous:", 1, 1, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovSlider, "setValue:forKey:", 2, SBMakeNum(ops, fmt, strCls, 50.0, error), SBMakeStr(ops, strCls, "minimumValue", error), 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovSlider, "setValue:forKey:", 2, SBMakeNum(ops, fmt, strCls, 115.0, error), SBMakeStr(ops, strCls, "maximumValue", error), 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovSlider, "setValue:forKey:", 2, SBMakeNum(ops, fmt, strCls, initialSettings.wideCamFOV, error), SBMakeStr(ops, strCls, "value", error), 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, fovSlider, fmt, strCls, (menuW - 28.0) * 0.5, 36.0, menuW - 52.0, 24.0, error);
    ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, fovSlider, 0, 0, 0, NULL, error);

    // Bottom Strip: Icon corner presets & screen orientation override
    static const char *kPosTitles[4] = {"Trái Trên", "Phải Trên", "Trái Giữa", "Phải Giữa"};
    static const char *kOriTitles[3] = {"Tự Động", "Ngang Trái", "Ngang Phải"};
    for (int i = 0; i < 4; ++i) {
        uint64_t b = 0;
        ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &b, error);
        uint64_t bg = (i == 0) ? gSB.pillActiveBgVA : gSB.pillDimBgVA;
        ops->sendMsg(ops->ctx, b, "setBackgroundColor:", 1, bg, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, b, "setTitle:forState:", 2, SBMakeStr(ops, strCls, kPosTitles[i], error), 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, b, "setTitleColor:forState:", 2, whiteCol, 0, 0, 0, NULL, error);
        if (fontTiny) ops->sendMsg(ops->ctx, b, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, b, fmt, strCls, 55.0 + i * 82.0, 286.0, 76.0, 24.0, error);
        SBSetViewCornerAndBorder(ops, b, fmt, strCls, 8.0, 0.0, 0, error);
        ops->sendMsg(ops->ctx, b, "addTarget:action:forControlEvents:", 3,
                     eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error);
        ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, b, 0, 0, 0, NULL, error);
        gSB.posBtnVA[i] = b;
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlPosColorBase + i * 8, &bg, 8);
    }
    for (int i = 0; i < 3; ++i) {
        uint64_t b = 0;
        ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &b, error);
        uint64_t bg = (i == 0) ? gSB.pillActiveBgVA : gSB.pillDimBgVA;
        ops->sendMsg(ops->ctx, b, "setBackgroundColor:", 1, bg, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, b, "setTitle:forState:", 2, SBMakeStr(ops, strCls, kOriTitles[i], error), 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, b, "setTitleColor:forState:", 2, whiteCol, 0, 0, 0, NULL, error);
        if (fontTiny) ops->sendMsg(ops->ctx, b, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, b, fmt, strCls, 69.0 + i * 109.0, 314.0, 102.0, 24.0, error);
        SBSetViewCornerAndBorder(ops, b, fmt, strCls, 8.0, 0.0, 0, error);
        ops->sendMsg(ops->ctx, b, "addTarget:action:forControlEvents:", 3,
                     eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error);
        ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, b, 0, 0, 0, NULL, error);
        gSB.oriBtnVA[i] = b;
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOriColorBase + i * 8, &bg, 8);
    }

    ops->sendMsg(ops->ctx, menuWin, "setHidden:", 1, 1, 0, 0, 0, NULL, error);

    if (ops->phasePause && !ops->phasePause(ops->ctx, @"astra-phase-4", error)) return NO;

    // 10. Enable device orientation notifications
    uint64_t curDevice = 0;
    ops->sendMsg(ops->ctx, devCls, "currentDevice", 0, 0, 0, 0, 0, &curDevice, error);
    if (curDevice) {
        ops->sendMsg(ops->ctx, curDevice, "beginGeneratingDeviceOrientationNotifications", 0, 0, 0, 0, 0, NULL, error);
    }

    // 11. Initialize dynamic control slots
    uint8_t bTrue = 1, bFalse = 0;
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &bTrue, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconHidden, &bFalse, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &bFalse, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayRotNum, &gSB.numZeroVA, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayWidthNum, &gSB.numPortWVA, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHgtNum, &gSB.numPortHVA, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconPosXNum, &gSB.iconPosXVA[0][0], 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconPosYNum, &gSB.iconPosYVA[0][0], 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconRotNum, &gSB.numZeroVA, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuRotNum, &gSB.numZeroVA, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlStatusCStr, "Chờ Free Fire VN...", 20);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFovCStr, fovInitBuf, strlen(fovInitBuf) + 1);
    float initSliderFov = initialSettings.wideCamFOV;
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlSliderFOV, &initSliderFov, sizeof(float));

    // 12. Populate autonomous tickOps invocations (30Hz)
    SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.frameDataObj[0], "setLength:", gSB.ctrlVA + kSBCtrlLen0, 2, error);
    SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.frameDataObj[1], "setLength:", gSB.ctrlVA + kSBCtrlLen1, 2, error);

    // [UIImage imageWithData:*activeDataPtr] -> [overlayIV setImage:]
    uint64_t invImg = SBCreateInv(ops, invCls, imgCls, "imageWithData:", keepAlive, error);
    uint64_t invImgBind = SBCreateInv(ops, invCls, invImg, "setArgument:atIndex:", keepAlive, error);
    uint64_t actSlotBox = SBAlloc(ops, 8, error), idx2Box = SBAlloc(ops, 8, error);
    uint64_t actPtrSlot = gSB.ctrlVA + kSBCtrlActiveDataPtr, idx2 = 2;
    FFProcMemWriteForTarget(&gSB.target, actSlotBox, &actPtrSlot, 8);
    FFProcMemWriteForTarget(&gSB.target, idx2Box, &idx2, 8);
    ops->sendMsg(ops->ctx, invImgBind, "setArgument:atIndex:", 2, actSlotBox, 2, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, invImgBind, "setArgument:atIndex:", 2, idx2Box, 3, 0, 0, NULL, error);

    uint64_t invImgRet = SBCreateInv(ops, invCls, invImg, "getReturnValue:", keepAlive, error);
    uint64_t scrImgBox = SBAlloc(ops, 8, error);
    uint64_t scrImgSlot = gSB.ctrlVA + kSBCtrlScratchImgPtr;
    FFProcMemWriteForTarget(&gSB.target, scrImgBox, &scrImgSlot, 8);
    ops->sendMsg(ops->ctx, invImgRet, "setArgument:atIndex:", 2, scrImgBox, 2, 0, 0, NULL, error);

    ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invImgBind, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invImg, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invImgRet, 0, 0, 0, NULL, error);
    SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, overlayIV, "setImage:", gSB.ctrlVA + kSBCtrlScratchImgPtr, 2, error);

    // Visibility setters
    SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, menuWin, "setHidden:", gSB.ctrlVA + kSBCtrlMenuHidden, 2, error);
    SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, iconWin, "setHidden:", gSB.ctrlVA + kSBCtrlIconHidden, 2, error);
    SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, overlayWin, "setHidden:", gSB.ctrlVA + kSBCtrlOverlayHidden, 2, error);

    // Layer transform & position updaters
    uint64_t kRotZ = SBMakeStr(ops, strCls, "transform.rotation.z", error);
    uint64_t kBW   = SBMakeStr(ops, strCls, "bounds.size.width", error);
    uint64_t kBH   = SBMakeStr(ops, strCls, "bounds.size.height", error);
    uint64_t kPX   = SBMakeStr(ops, strCls, "position.x", error);
    uint64_t kPY   = SBMakeStr(ops, strCls, "position.y", error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, kRotZ, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, kBW,   0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, kBH,   0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, kPX,   0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, kPY,   0, 0, 0, NULL, error);
    uint64_t overLayer = 0, iconLayer = 0, menuLayer = 0;
    ops->sendMsg(ops->ctx, overlayIV, "layer", 0, 0, 0, 0, 0, &overLayer, error);
    ops->sendMsg(ops->ctx, iconWin, "layer", 0, 0, 0, 0, 0, &iconLayer, error);
    ops->sendMsg(ops->ctx, menuWin, "layer", 0, 0, 0, 0, 0, &menuLayer, error);
    SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, overLayer, gSB.ctrlVA + kSBCtrlOverlayRotNum, kRotZ, error);
    SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, overLayer, gSB.ctrlVA + kSBCtrlOverlayWidthNum, kBW, error);
    SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, overLayer, gSB.ctrlVA + kSBCtrlOverlayHgtNum, kBH, error);
    SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, iconLayer, gSB.ctrlVA + kSBCtrlIconPosXNum, kPX, error);
    SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, iconLayer, gSB.ctrlVA + kSBCtrlIconPosYNum, kPY, error);
    SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, iconLayer, gSB.ctrlVA + kSBCtrlIconRotNum, kRotZ, error);
    SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, menuLayer, gSB.ctrlVA + kSBCtrlMenuRotNum, kRotZ, error);

    // Input telemetry getters
    SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, eventQueue, "count", gSB.ctrlVA + kSBCtrlEventCount, error);
    SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, eventQueue, "lastObject", gSB.ctrlVA + kSBCtrlLastEventBtn, error);
    SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, fovSlider, "value", gSB.ctrlVA + kSBCtrlSliderFOV, error);
    if (curDevice) {
        SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, curDevice, "orientation", gSB.ctrlVA + kSBCtrlDeviceOri, error);
    }

    // Dynamic status & FOV label string updaters ([NSString stringWithUTF8String:] -> setText:)
    uint64_t invStatMake = SBCreateInv(ops, invCls, strCls, "stringWithUTF8String:", keepAlive, error);
    uint64_t statCStrBox = SBAlloc(ops, 8, error), statPtrVal = gSB.ctrlVA + kSBCtrlStatusCStr;
    FFProcMemWriteForTarget(&gSB.target, statCStrBox, &statPtrVal, 8);
    ops->sendMsg(ops->ctx, invStatMake, "setArgument:atIndex:", 2, statCStrBox, 2, 0, 0, NULL, error);
    uint64_t invStatRet = SBCreateInv(ops, invCls, invStatMake, "getReturnValue:", keepAlive, error);
    uint64_t scrStatBox = SBAlloc(ops, 8, error), scrStatSlot = gSB.ctrlVA + kSBCtrlScratchStatStr;
    FFProcMemWriteForTarget(&gSB.target, scrStatBox, &scrStatSlot, 8);
    ops->sendMsg(ops->ctx, invStatRet, "setArgument:atIndex:", 2, scrStatBox, 2, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invStatMake, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invStatRet, 0, 0, 0, NULL, error);
    SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, statusLbl, "setText:", gSB.ctrlVA + kSBCtrlScratchStatStr, 2, error);

    uint64_t invFovMake = SBCreateInv(ops, invCls, strCls, "stringWithUTF8String:", keepAlive, error);
    uint64_t fovCStrBox = SBAlloc(ops, 8, error), fovPtrVal = gSB.ctrlVA + kSBCtrlFovCStr;
    FFProcMemWriteForTarget(&gSB.target, fovCStrBox, &fovPtrVal, 8);
    ops->sendMsg(ops->ctx, invFovMake, "setArgument:atIndex:", 2, fovCStrBox, 2, 0, 0, NULL, error);
    uint64_t invFovRet = SBCreateInv(ops, invCls, invFovMake, "getReturnValue:", keepAlive, error);
    uint64_t scrFovBox = SBAlloc(ops, 8, error), scrFovSlot = gSB.ctrlVA + kSBCtrlScratchFovStr;
    FFProcMemWriteForTarget(&gSB.target, scrFovBox, &scrFovSlot, 8);
    ops->sendMsg(ops->ctx, invFovRet, "setArgument:atIndex:", 2, scrFovBox, 2, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invFovMake, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invFovRet, 0, 0, 0, NULL, error);
    SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, fovValLbl, "setText:", gSB.ctrlVA + kSBCtrlScratchFovStr, 2, error);

    // Toggle badge text/color updaters
    for (int i = 0; i < 8; ++i) {
        SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[i], "setText:", gSB.ctrlVA + kSBCtrlBadgeStrBase + i * 8, 2, error);
        SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[i], "setTextColor:", gSB.ctrlVA + kSBCtrlBadgeColorBase + i * 8, 2, error);
    }
    for (int i = 0; i < 4; ++i) {
        SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.posBtnVA[i], "setBackgroundColor:", gSB.ctrlVA + kSBCtrlPosColorBase + i * 8, 2, error);
    }
    for (int i = 0; i < 3; ++i) {
        SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.oriBtnVA[i], "setBackgroundColor:", gSB.ctrlVA + kSBCtrlOriColorBase + i * 8, 2, error);
    }

    // 13. Master NSTimer calling [tickOps makeObjectsPerformSelector:@selector(invoke)] every ~33ms (30Hz)
    uint64_t masterInv = SBCreateInv(ops, invCls, tickOps, "makeObjectsPerformSelector:", keepAlive, error);
    uint64_t invokeSel = ops->sel(ops->ctx, "invoke");
    uint64_t invokeSelBox = SBAlloc(ops, 8, error);
    FFProcMemWriteForTarget(&gSB.target, invokeSelBox, &invokeSel, 8);
    ops->sendMsg(ops->ctx, masterInv, "setArgument:atIndex:", 2, invokeSelBox, 2, 0, 0, NULL, error);

    uint64_t atofFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "atof");
    uint64_t intervalCStr = SBAlloc(ops, 16, error);
    FFProcMemWriteForTarget(&gSB.target, intervalCStr, "0.033", 6);
    if (atofFn) {
        uint64_t atofArg = intervalCStr;
        ops->callFn(ops->ctx, atofFn, 1, &atofArg, NULL, error);
    }
    uint64_t timer = 0;
    if (!ops->sendMsg(ops->ctx, timerCls, "scheduledTimerWithTimeInterval:invocation:repeats:", 2,
                      masterInv, 1, 0, 0, &timer, error) || !timer) {
        return NO;
    }
    ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, timer, 0, 0, 0, NULL, error);

    SB_LOG(@"[AstraHUD] SpringBoard HUD initialized: icon=0x%llx menu=0x%llx overlay=0x%llx",
           iconWin, menuWin, overlayWin);
    return YES;
    #undef SB_LOG
}

#pragma mark - Public Control API

BOOL SBOverlayStart(FFHUDSettings *ioSettings,
                    void (^logger)(NSString *line),
                    NSString **outError) {
    if (!ioSettings) return NO;
    if (gSB.started) {
        SBOverlaySetActive(YES);
        return YES;
    }

    NSString *errStr = nil;
    if (!FFProcMemAttachHandle(@[@"SpringBoard"], &gSB.target, &errStr)) {
        if (outError) *outError = errStr ?: @"Không tìm thấy SpringBoard";
        return NO;
    }

    // Record Portrait reference bounds of main screen on main thread
    __block CGSize scrBounds = CGSizeZero;
    if ([NSThread isMainThread]) {
        scrBounds = UIScreen.mainScreen.bounds.size;
    } else {
        dispatch_sync(dispatch_get_main_queue(), ^{
            scrBounds = UIScreen.mainScreen.bounds.size;
        });
    }
    CGFloat minSide = fmin(scrBounds.width, scrBounds.height);
    CGFloat maxSide = fmax(scrBounds.width, scrBounds.height);
    if (minSide < 200.0) { minSide = 393.0; maxSide = 852.0; }
    gSB.portraitBounds = CGSizeMake(minSide, maxSide);

    FFHUDSettings snapshot = *ioSettings;
    NSError *rcErr = nil;
    RCDemoTarget tgt = RCDemoCurrentTarget();
    BOOL ok = NO;
    RCSpringBoardSessionBlock block = ^BOOL(const RCSpringBoardSessionOps *ops, NSError **bErr) {
        return SBRunSetupInSpringBoard(ops, snapshot, logger, bErr);
    };

    if (tgt == RCDemoTargetDuo) {
        RCDuoWorkerIOPrepareLocalToken();
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            RCDuoWorkerIOServer();
        });
        RCDuoWorkerIO io = {.fd = -1};
        BOOL connected = RCDuoWorkerIOConnect(&io, NULL, &rcErr);
        BOOL attached = connected && krw_duo_attach_worker_io(&io, &rcErr);
        if (attached) {
            ok = krw_duo_run_custom_session(block, ^(NSString *line) {
                if (logger) logger(line);
            }, &rcErr);
            krw_duo_detach_worker_io();
        }
        if (io.fd >= 0 && !krw_duo_worker_io_quarantined()) {
            RCDuoWorkerIOQuiesce(&io, NULL);
            RCDuoWorkerIOClose(&io);
        }
    } else if (tgt == RCDemoTargetLegacy) {
        if (!rc_compat_init()) {
            if (outError) *outError = @"Legacy compatibility layout unavailable (rc_compat_init)";
            return NO;
        }
        const BOOL useSocket = krw_uses_socket_carrier();
        NSString *bulkErr = nil;
        if (!useSocket && (!RCBulkSessionAdmit(&bulkErr) || !RCBulkSessionBegin(&bulkErr))) {
            if (outError) *outError = bulkErr ?: @"Bulk session failed on Legacy";
            return NO;
        }
        ok = (rc_run_custom_session(block, &rcErr) == 0);
        if (!useSocket) {
            NSString *endErr = nil;
            RCBulkSessionEnd(&endErr);
        }
    } else {
        if (outError) *outError = @"Thiết bị chưa resolve được layout KRW";
        return NO;
    }

    if (!ok) {
        if (outError) *outError = rcErr.localizedDescription ?: @"Lỗi khởi tạo HUD SpringBoard";
        return NO;
    }

    gSB.started = YES;
    gSB.menuOpen = NO;
    gSB.iconPreset = SBIconPresetTopLeft;
    gSB.orientationMode = SBOrientationAuto;
    gSB.lastAppliedOri = 1;
    gSB.lastAppliedPreset = SBIconPresetTopLeft;
    gSB.lastObservedSliderFOV = ioSettings->wideCamFOV;
    gSB.lastDisplayedFOV = ioSettings->wideCamFOV;
    gSB.sliderInitialized = YES;
    gSB.lastHandledEventCount = 0;
    return YES;
}

void SBOverlaySetActive(BOOL active) {
    if (!gSB.started || !gSB.ctrlVA) return;
    uint8_t hidden = active ? 0 : 1;
    uint8_t menuHide = active ? (gSB.menuOpen ? 0 : 1) : 1;
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconHidden, &hidden, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &hidden, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &menuHide, 1);
}

void SBOverlayPushPNGFrame(NSData *pngData) {
    if (!gSB.started || !gSB.ctrlVA) return;
    const uint8_t *bytes = NULL;
    size_t len = 0;
    if (pngData && pngData.length > 0 && pngData.length <= kSBFrameCapacity) {
        bytes = (const uint8_t *)pngData.bytes;
        len = pngData.length;
    } else {
        bytes = gSB.blankPngBytes;
        len = (size_t)gSB.blankPngLen;
    }
    if (!bytes || len == 0) return;

    int slot = gSB.writeSlot;
    uint64_t destVA = gSB.frameBytesVA[slot];
    uint64_t lenOff = (slot == 0) ? kSBCtrlLen0 : kSBCtrlLen1;
    uint64_t len64 = (uint64_t)len;

    if (!FFProcMemWriteForTarget(&gSB.target, destVA, bytes, len)) return;
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + lenOff, &len64, sizeof(len64));
    usleep(120); // Allow any in-flight 30Hz timer tick to finish before swapping buffer pointer
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveDataPtr, &gSB.frameDataObj[slot], 8);
    gSB.writeSlot = 1 - slot;
}

static void SBApplyToggleVisuals(const FFHUDSettings *s) {
    BOOL vals[8] = {
        s->espEnabled, s->showLine, s->showBox, s->showHP,
        s->showName, s->showDistance, s->showSkeleton, s->wideCamEnabled
    };
    for (int i = 0; i < 8; ++i) {
        uint64_t strPtr = vals[i] ? gSB.onStrVA : gSB.offStrVA;
        uint64_t colPtr = vals[i] ? gSB.greenColorVA : gSB.mutedColorVA;
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeStrBase + i * 8, &strPtr, 8);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeColorBase + i * 8, &colPtr, 8);
    }
}

void SBOverlayPollAndSync(FFHUDSettings *ioSettings,
                          BOOL inMatch,
                          int32_t enemyCount,
                          NSString *statusSummary,
                          SBLiveHUDState *outState) {
    if (outState) memset(outState, 0, sizeof(*outState));
    if (!gSB.started || !gSB.ctrlVA || !ioSettings) return;

    BOOL settingsChanged = NO;
    BOOL fovChanged = NO;

    // 1. Poll button taps from SpringBoard eventQueue
    uint64_t evCount = FFProcReadU64ForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlEventCount);
    if (evCount > gSB.lastHandledEventCount) {
        uint64_t tappedBtn = FFProcReadU64ForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlLastEventBtn);
        gSB.lastHandledEventCount = evCount;

        if (tappedBtn == gSB.iconBtnVA) {
            gSB.menuOpen = !gSB.menuOpen;
            uint8_t mh = gSB.menuOpen ? 0 : 1;
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &mh, 1);
        } else if (tappedBtn == gSB.closeBtnVA) {
            gSB.menuOpen = NO;
            uint8_t mh = 1;
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &mh, 1);
        } else {
            for (int i = 0; i < 8; ++i) {
                if (tappedBtn == gSB.toggleBtnVA[i]) {
                    switch (i) {
                        case 0: ioSettings->espEnabled     = !ioSettings->espEnabled; break;
                        case 1: ioSettings->showLine       = !ioSettings->showLine; break;
                        case 2: ioSettings->showBox        = !ioSettings->showBox; break;
                        case 3: ioSettings->showHP         = !ioSettings->showHP; break;
                        case 4: ioSettings->showName       = !ioSettings->showName; break;
                        case 5: ioSettings->showDistance   = !ioSettings->showDistance; break;
                        case 6: ioSettings->showSkeleton   = !ioSettings->showSkeleton; break;
                        case 7: ioSettings->wideCamEnabled = !ioSettings->wideCamEnabled; break;
                    }
                    settingsChanged = YES;
                    SBApplyToggleVisuals(ioSettings);
                    break;
                }
            }
            for (int i = 0; i < 4; ++i) {
                if (tappedBtn == gSB.posBtnVA[i]) {
                    gSB.iconPreset = (SBIconPreset)i;
                    for (int p = 0; p < 4; ++p) {
                        uint64_t bg = (p == i) ? gSB.pillActiveBgVA : gSB.pillDimBgVA;
                        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlPosColorBase + p * 8, &bg, 8);
                    }
                    break;
                }
            }
            for (int i = 0; i < 3; ++i) {
                if (tappedBtn == gSB.oriBtnVA[i]) {
                    gSB.orientationMode = (SBOrientationMode)i;
                    for (int p = 0; p < 3; ++p) {
                        uint64_t bg = (p == i) ? gSB.pillActiveBgVA : gSB.pillDimBgVA;
                        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOriColorBase + p * 8, &bg, 8);
                    }
                    break;
                }
            }
        }
    }

    // 2. Poll UISlider float value continuously when menu is open or slider moves
    float liveSlider = FFProcReadF32ForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlSliderFOV);
    if (liveSlider >= 49.0f && liveSlider <= 116.0f &&
        fabsf(liveSlider - gSB.lastObservedSliderFOV) >= 0.4f) {
        gSB.lastObservedSliderFOV = liveSlider;
        ioSettings->wideCamFOV = liveSlider;
        fovChanged = YES;
        settingsChanged = YES;
    }
    if (fabsf(ioSettings->wideCamFOV - gSB.lastDisplayedFOV) >= 0.4f) {
        gSB.lastDisplayedFOV = ioSettings->wideCamFOV;
        char fbuf[32];
        snprintf(fbuf, sizeof(fbuf), "FOV: %.0f°", ioSettings->wideCamFOV);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFovCStr, fbuf, strlen(fbuf) + 1);
    }

    // 3. Determine effective screen orientation & sync transforms
    NSInteger effectiveOri = 1;
    if (gSB.orientationMode == SBOrientationLandscapeLeft) {
        effectiveOri = 3;
    } else if (gSB.orientationMode == SBOrientationLandscapeRight) {
        effectiveOri = 4;
    } else if (gSB.orientationMode == SBOrientationAuto) {
        int64_t devOri = 1;
        FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlDeviceOri, &devOri, sizeof(devOri));
        if (devOri == 3 || devOri == 4) {
            effectiveOri = (NSInteger)devOri;
        } else if (inMatch) {
            effectiveOri = (gSB.lastAppliedOri == 4) ? 4 : 3;
        }
    }

    if (effectiveOri != gSB.lastAppliedOri || gSB.iconPreset != gSB.lastAppliedPreset) {
        gSB.lastAppliedOri = effectiveOri;
        gSB.lastAppliedPreset = gSB.iconPreset;
        int oi = (effectiveOri == 3) ? 1 : ((effectiveOri == 4) ? 2 : 0);
        uint64_t rotVA = (oi == 1) ? gSB.numPos90VA : ((oi == 2) ? gSB.numNeg90VA : gSB.numZeroVA);
        uint64_t wVA = (oi == 0) ? gSB.numPortWVA : gSB.numPortHVA;
        uint64_t hVA = (oi == 0) ? gSB.numPortHVA : gSB.numPortWVA;
        int pi = (int)gSB.iconPreset;
        if (pi < 0 || pi > 3) pi = 0;

        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayRotNum, &rotVA, 8);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayWidthNum, &wVA, 8);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHgtNum, &hVA, 8);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconPosXNum, &gSB.iconPosXVA[oi][pi], 8);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconPosYNum, &gSB.iconPosYVA[oi][pi], 8);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconRotNum, &rotVA, 8);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuRotNum, &rotVA, 8);
    }

    // 4. Update status text when changed
    NSString *effectiveStat = statusSummary ?: (inMatch
        ? [NSString stringWithFormat:@"Trong trận • %d mục tiêu", (int)enemyCount]
        : @"Chờ vào trận Free Fire VN");
    if (![effectiveStat isEqualToString:gSBLastStatusStr]) {
        gSBLastStatusStr = [effectiveStat copy];
        char sbuf[128] = {0};
        strlcpy(sbuf, effectiveStat.UTF8String, sizeof(sbuf));
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlStatusCStr, sbuf, strlen(sbuf) + 1);
    }

    // 5. Sync app-side settings changes back to SpringBoard badges only when changed
    if (!gSB.hasSyncedSettings || memcmp(ioSettings, &gSB.lastSyncedSettings, sizeof(*ioSettings)) != 0) {
        SBApplyToggleVisuals(ioSettings);
        gSB.lastSyncedSettings = *ioSettings;
        gSB.hasSyncedSettings = YES;
    }

    if (outState) {
        outState->isActive = gSB.started;
        outState->menuOpen = gSB.menuOpen;
        outState->iconPreset = gSB.iconPreset;
        outState->orientationMode = gSB.orientationMode;
        BOOL land = (effectiveOri == 3 || effectiveOri == 4);
        outState->logicalScreenSize = land
            ? CGSizeMake(gSB.portraitBounds.height, gSB.portraitBounds.width)
            : gSB.portraitBounds;
        outState->sliderFOV = ioSettings->wideCamFOV;
        outState->sliderFOVChanged = fovChanged;
        outState->settingsChanged = settingsChanged;
    }
}

void SBOverlayResetState(void) {
    if (gSB.started) {
        SBOverlaySetActive(NO);
        usleep(50000);
    }
    gSBLastStatusStr = nil;
    memset(&gSB, 0, sizeof(gSB));
}
