#import "sb_overlay_bridge.h"
#import "hud_renderer.h"
#import "ff_proc_mem.h"
#import "demo_target.h"
#import "krw_private.h"
#import "bulk_session_lease.h"
#import "rc_compat.h"
#import "remotecall.h"
#import "duo_milestone.h"
#import "duo_worker_io.h"

#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

static const size_t kSBFrameCapacity = 512 * 1024; // 512 KB per ping-pong Retina PNG slot
static const size_t kSBCtrlArenaSize = 16384;      // 0x000..0x47F slots, 0x480..0x3FFF scratch

// Layout inside SpringBoard's shared control block (`gSB.ctrlVA`)
enum {
    kSBCtrlActiveBufPtr    = 0x000, // uint64_t (gSB.frameBytesVA[slot])
    kSBCtrlActiveBufLen    = 0x008, // uint64_t
    kSBCtrlScratchDataPtr  = 0x010, // uint64_t (NSData *)
    kSBCtrlScratchImgPtr   = 0x018, // uint64_t (UIImage *)
    kSBCtrlMenuHidden      = 0x020, // uint8_t BOOL
    kSBCtrlIconHidden      = 0x024, // uint8_t BOOL
    kSBCtrlOverlayHidden   = 0x028, // uint8_t BOOL
    kSBCtrlEventCount      = 0x030, // uint64_t
    kSBCtrlLastEventBtn    = 0x038, // uint64_t (UIButton *)
    kSBCtrlSliderFOV       = 0x040, // float
    kSBCtrlDeviceOri       = 0x048, // int64_t (`UIInterfaceOrientation`)
    kSBCtrlIconTargetX     = 0x050, // double (contiguous 16B X/Y)
    kSBCtrlIconTargetY     = 0x058, // double
    kSBCtrlScratchStatStr  = 0x060, // NSString *
    kSBCtrlScratchFovStr   = 0x068, // NSString *
    kSBCtrlScratchNum      = 0x070, // NSNumber *
    kSBCtrlBadgeStrBase    = 0x080, // 8 x uint64_t (NSString *)
    kSBCtrlBadgeColorBase  = 0x0C0, // 8 x uint64_t (UIColor *)
    kSBCtrlMenuTargetX     = 0x100, // double (contiguous 16B X/Y)
    kSBCtrlMenuTargetY     = 0x108, // double
    kSBCtrlIconPanState    = 0x110, // int64_t
    kSBCtrlIconPanPt       = 0x118, // double x, double y (16 bytes)
    kSBCtrlMenuPanState    = 0x128, // int64_t
    kSBCtrlMenuPanPt       = 0x130, // double x, double y (16 bytes)
    kSBCtrlWinRotRad       = 0x140, // double
    kSBCtrlMenuWinW        = 0x148, // double
    kSBCtrlMenuWinH        = 0x150, // double
    kSBCtrlMenuCardX       = 0x158, // double
    kSBCtrlMenuCardY       = 0x160, // double
    kSBCtrlOriColBase      = 0x168, // 3 x uint64_t (UIColor *)
    kSBCtrlTestHidden      = 0x180, // uint8_t BOOL (direct test banner on overlayWin)
    kSBCtrlReadOvHidden    = 0x184, // uint8_t BOOL ([overlayWin isHidden])
    kSBCtrlReadOvIVHidden  = 0x188, // uint8_t BOOL ([overlayIV isHidden])
    kSBCtrlReadOvLevel     = 0x190, // double ([overlayWin windowLevel])
    kSBCtrlReadOvAlpha     = 0x198, // double ([overlayWin alpha])
    kSBCtrlReadOvFrame     = 0x1A0, // CGRect (32 bytes: [overlayWin frame])
    kSBCtrlReadOvIVFrame   = 0x1C0, // CGRect (32 bytes: [overlayIV frame])
    kSBCtrlReadOvIVImg     = 0x1E0, // uint64_t ([overlayIV image])
    kSBCtrlAimFovSlider    = 0x1F0, // float (40..260)
    kSBCtrlScratchAimFovStr= 0x1F8, // NSString *
    kSBCtrlCamBadgeStr     = 0x200, // NSString * (toggle 8: Cam Xa)
    kSBCtrlCamBadgeCol     = 0x208, // UIColor *
    kSBCtrlAimBadgeStr     = 0x210, // NSString * (toggle 9: Aimbot)
    kSBCtrlAimBadgeCol     = 0x218, // UIColor *
    kSBCtrlStatusCStr      = 0x220, // char[128]
    kSBCtrlFovCStr         = 0x2A0, // char[64]
    kSBCtrlAimFovCStr      = 0x2E0, // char[32]
    kSBCtrlTempCStr        = 0x300, // char[256]
    kSBCtrlTileBgBase      = 0x400, // 11 x uint64_t (0x400..0x457)
    kSBCtrlFovCircBadgeStr = 0x458, // NSString * (toggle 10: Vòng FOV)
    kSBCtrlFovCircBadgeCol = 0x460, // UIColor *
    kSBCtrlBoneColBase     = 0x468, // 3 x uint64_t (0x468..0x47F)
    kSBCtrlModeColBase     = 0x480, // 4 x uint64_t (0x480..0x49F)
    kSBCtrlBumpBase        = 0x4C0, // bump allocations inside SpringBoard
};

static struct {
    BOOL started;
    BOOL active;
    FFTargetProcessInfo target;

    CGSize portraitBounds;
    uint64_t ctrlVA;
    uint64_t bumpCursor;
    uint64_t frameBytesVA[2];
    int writeSlot;

    uint64_t overlayWinVA;
    uint64_t overlayIVVA;
    uint64_t testBannerVA;
    BOOL testOverlayEnabled;

    uint64_t iconTapVA;
    uint64_t closeBtnVA;
    uint64_t toggleBtnVA[11];
    uint64_t boneBtnVA[3];
    uint64_t modeBtnVA[4];
    uint64_t oriBtnVA[3];

    uint64_t onStrVA;
    uint64_t offStrVA;
    uint64_t greenColorVA;
    uint64_t mutedColorVA;
    uint64_t tileOnBgVA;
    uint64_t tileOffBgVA;
    uint64_t oriIdleColorVA;
    uint64_t oriActiveColorVA;

    // Cached KVC keyPath strings (created once and retained in keepAlive)
    uint64_t kBW, kBH, kPX, kPY, kRotZ, kCornerRadius, kBorderWidth;

    uint64_t blankPngLen;
    uint8_t blankPngBytes[128];

    uint64_t lastHandledEventCount;
    BOOL menuOpen;
    SBOrientationMode orientationMode;
    SBOrientationMode lastSyncedOriMode;
    BOOL hasSyncedOriMode;
    CGPoint iconPos;
    CGPoint menuPos;
    BOOL draggingIcon;
    BOOL draggingMenu;
    CGPoint iconDragOffset;
    CGPoint menuDragOffset;
    double lastAppliedRot;
    NSInteger lastEffOri;
    float lastObservedSliderFOV;
    float lastDisplayedFOV;
    float lastObservedAimFov;
    float lastDisplayedAimFov;
    FFHUDSettings lastSyncedSettings;
    BOOL hasSyncedSettings;
} gSB;

static NSString *gSBLastStatusStr = nil;

#pragma mark - PNG & Local UIKit Context Helpers

static NSData *SBBuildMinimalTransparentPNG(void) {
    static const uint8_t px[4] = {0, 0, 0, 0};
    return HUDEncodeRGBAPixelsToPNG(px, 1, 1, 4);
}

static UIWindowScene *SBActiveForegroundScene(void) {
    UIWindowScene *fallback = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)s;
        if (!fallback) fallback = ws;
        if (ws.activationState == UISceneActivationStateForegroundActive) {
            return ws;
        }
    }
    return fallback;
}

/// Safely reads the active window scene bounds without mutating UIKit state or spinning nested runloops.
static void SBResolveScreenBounds(CGSize *outScreenSize) {
    UIWindowScene *scene = SBActiveForegroundScene();
    if (outScreenSize) {
        if (scene) {
            *outScreenSize = scene.screen.bounds.size;
        } else {
            *outScreenSize = CGSizeMake(390.0, 844.0);
        }
    }
}

#pragma mark - Remote Setup Helpers

#define SB_CHECK(cond) do { if (!(cond)) return NO; } while (0)

static uint64_t SBAllocRemote(const RCSpringBoardSessionOps *ops, size_t bytes, NSError **error) {
    uint64_t callocFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "calloc");
    if (!callocFn) return 0;
    uint64_t args[2] = {1, (uint64_t)bytes};
    uint64_t out = 0;
    if (!ops->callFn(ops->ctx, callocFn, 2, args, &out, error)) return 0;
    return out;
}

static uint64_t SBBumpAlloc(size_t bytes) {
    size_t aligned = (bytes + 7U) & ~7ULL;
    if (!gSB.ctrlVA || gSB.bumpCursor + aligned > kSBCtrlArenaSize) return 0;
    uint64_t addr = gSB.ctrlVA + gSB.bumpCursor;
    gSB.bumpCursor += aligned;
    return addr;
}

static BOOL SBKeep(const RCSpringBoardSessionOps *ops, uint64_t keepAlive, uint64_t obj, NSError **error) {
    if (keepAlive && obj) {
        return ops->sendMsg(ops->ctx, keepAlive, "addObject:", 1, obj, 0, 0, 0, NULL, error);
    }
    return YES;
}

static uint64_t SBMakeStr(const RCSpringBoardSessionOps *ops,
                          uint64_t strCls,
                          uint64_t keepAlive,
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
                      gSB.ctrlVA + kSBCtrlTempCStr, 0, 0, 0, &obj, error) || !obj) {
        return 0;
    }
    if (!SBKeep(ops, keepAlive, obj, error)) return 0;
    return obj;
}

static uint64_t SBMakeNum(const RCSpringBoardSessionOps *ops,
                          uint64_t cfNumberCreateFn,
                          uint64_t keepAlive,
                          NSMutableDictionary<NSString *, NSNumber *> *numCache,
                          double val,
                          NSError **error) {
    char keyBuf[64];
    snprintf(keyBuf, sizeof(keyBuf), "%.4f", val);
    NSString *key = numCache ? [NSString stringWithUTF8String:keyBuf] : nil;
    if (key && numCache[key]) {
        return numCache[key].unsignedLongLongValue;
    }
    if (!cfNumberCreateFn) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.SB" code:20
                                            userInfo:@{NSLocalizedDescriptionKey: @"CFNumberCreate unavailable"}];
        return 0;
    }
    double dval = val;
    if (!FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTempCStr, &dval, sizeof(dval))) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.SB" code:20
                                            userInfo:@{NSLocalizedDescriptionKey: @"Failed writing CFNumber double"}];
        return 0;
    }
    uint64_t num = 0;
    uint64_t args[3] = {0, (uint64_t)kCFNumberDoubleType, gSB.ctrlVA + kSBCtrlTempCStr};
    if (!ops->callFn(ops->ctx, cfNumberCreateFn, 3, args, &num, error) || !num) return 0;
    uint64_t targetContainer = (key || keepAlive) ? keepAlive : 0;
    if (targetContainer && !SBKeep(ops, targetContainer, num, error)) return 0;
    if (key && numCache) {
        numCache[key] = @(num);
    }
    return num;
}

static uint64_t SBMakeColorRGBA(const RCSpringBoardSessionOps *ops,
                                uint64_t colorCls,
                                uint64_t cgColorSpace,
                                uint64_t cgColorCreateFn,
                                uint64_t cgColorReleaseFn,
                                double r, double g, double b, double a,
                                uint64_t keepAlive,
                                uint64_t *outCGColor,
                                NSError **error) {
    if (!colorCls || !cgColorSpace || !cgColorCreateFn) return 0;
    CGFloat comps[4] = {(CGFloat)r, (CGFloat)g, (CGFloat)b, (CGFloat)a};
    if (!FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTempCStr, comps, sizeof(comps))) {
        return 0;
    }
    uint64_t cgArgs[2] = {cgColorSpace, gSB.ctrlVA + kSBCtrlTempCStr};
    uint64_t cgCol = 0;
    if (!ops->callFn(ops->ctx, cgColorCreateFn, 2, cgArgs, &cgCol, error) || !cgCol) {
        return 0;
    }
    uint64_t uiCol = 0;
    if (!ops->sendMsg(ops->ctx, colorCls, "alloc", 0, 0, 0, 0, 0, &uiCol, error) || !uiCol ||
        !ops->sendMsg(ops->ctx, uiCol, "initWithCGColor:", 1, cgCol, 0, 0, 0, &uiCol, error) || !uiCol) {
        if (cgColorReleaseFn) ops->callFn(ops->ctx, cgColorReleaseFn, 1, &cgCol, NULL, error);
        return 0;
    }
    if (!SBKeep(ops, keepAlive, uiCol, error)) {
        if (cgColorReleaseFn) ops->callFn(ops->ctx, cgColorReleaseFn, 1, &cgCol, NULL, error);
        return 0;
    }
    if (outCGColor) {
        *outCGColor = cgCol;
    } else if (cgColorReleaseFn) {
        ops->callFn(ops->ctx, cgColorReleaseFn, 1, &cgCol, NULL, error);
    }
    return uiCol;
}

static uint64_t SBMakeCTFont(const RCSpringBoardSessionOps *ops,
                             uint64_t strCls,
                             uint64_t ctFontCreateFn,
                             uint64_t difftimeFn,
                             uint64_t keepAlive,
                             const char *fontName,
                             uint64_t ptSizeInt,
                             NSError **error) {
    if (!ctFontCreateFn || !difftimeFn || !fontName) return 0;
    uint64_t nameStr = SBMakeStr(ops, strCls, keepAlive, fontName, error);
    if (!nameStr) return 0;
    uint64_t dargs[2] = {ptSizeInt, 0};
    if (!ops->callFn(ops->ctx, difftimeFn, 2, dargs, NULL, error)) return 0;
    uint64_t fargs[2] = {nameStr, 0};
    uint64_t font = 0;
    if (!ops->callFn(ops->ctx, ctFontCreateFn, 2, fargs, &font, error) || !font) return 0;
    if (!SBKeep(ops, keepAlive, font, error)) return 0;
    return font;
}

static BOOL SBSetWindowLevel(const RCSpringBoardSessionOps *ops,
                             uint64_t winObj,
                             uint64_t difftimeFn,
                             uint64_t levelInt,
                             NSError **error) {
    if (!winObj || !difftimeFn) return NO;
    uint64_t dargs[2] = {levelInt, 0};
    if (!ops->callFn(ops->ctx, difftimeFn, 2, dargs, NULL, error)) return NO;
    return ops->sendMsg(ops->ctx, winObj, "setWindowLevel:", 0, 0, 0, 0, 0, NULL, error);
}

static BOOL SBSetLayerBoundsAndPos(const RCSpringBoardSessionOps *ops,
                                   uint64_t viewObj,
                                   uint64_t cfNumberCreateFn,
                                   uint64_t keepAlive,
                                   NSMutableDictionary<NSString *, NSNumber *> *numCache,
                                   double cx, double cy, double w, double h,
                                   NSError **error) {
    uint64_t layer = 0;
    if (!ops->sendMsg(ops->ctx, viewObj, "layer", 0, 0, 0, 0, 0, &layer, error) || !layer) return NO;

    uint64_t nW = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, w, error);
    uint64_t nH = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, h, error);
    uint64_t nX = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, cx, error);
    uint64_t nY = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, cy, error);
    if (!nW || !nH || !nX || !nY) return NO;

    return ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nW, gSB.kBW, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nH, gSB.kBH, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nX, gSB.kPX, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nY, gSB.kPY, 0, 0, NULL, error);
}

static BOOL SBSetViewCornerAndBorder(const RCSpringBoardSessionOps *ops,
                                     uint64_t viewObj,
                                     uint64_t cfNumberCreateFn,
                                     uint64_t keepAlive,
                                     NSMutableDictionary<NSString *, NSNumber *> *numCache,
                                     double cornerRadius,
                                     double borderWidth,
                                     uint64_t borderCGColor,
                                     NSError **error) {
    uint64_t layer = 0;
    if (!ops->sendMsg(ops->ctx, viewObj, "layer", 0, 0, 0, 0, 0, &layer, error) || !layer) return NO;
    uint64_t nR = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, cornerRadius, error);
    if (!nR || !ops->sendMsg(ops->ctx, layer, "setValue:forKey:", 2, nR, gSB.kCornerRadius, 0, 0, NULL, error)) {
        return NO;
    }
    if (borderWidth > 0.0 && borderCGColor) {
        uint64_t nBW = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, borderWidth, error);
        if (!nBW || !ops->sendMsg(ops->ctx, layer, "setValue:forKey:", 2, nBW, gSB.kBorderWidth, 0, 0, NULL, error)) {
            return NO;
        }
        if (!ops->sendMsg(ops->ctx, layer, "setBorderColor:", 1, borderCGColor, 0, 0, 0, NULL, error)) {
            return NO;
        }
    }
    return ops->sendMsg(ops->ctx, viewObj, "setClipsToBounds:", 1, 1, 0, 0, 0, NULL, error);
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
    if (!SBKeep(ops, keepAlive, inv, error)) return 0;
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

    uint64_t slotBoxVA = SBBumpAlloc(8);
    uint64_t idxBoxVA  = SBBumpAlloc(8);
    if (!slotBoxVA || !idxBoxVA) return NO;
    uint64_t idxVal = (uint64_t)argIndex;
    if (!FFProcMemWriteForTarget(&gSB.target, slotBoxVA, &slotVA, sizeof(slotVA)) ||
        !FFProcMemWriteForTarget(&gSB.target, idxBoxVA, &idxVal, sizeof(idxVal))) {
        return NO;
    }

    return ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, slotBoxVA, 2, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, idxBoxVA, 3, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invBind, 0, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invMain, 0, 0, 0, NULL, error);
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
    uint64_t outBoxVA = SBBumpAlloc(8);
    if (!outBoxVA) return NO;
    if (!FFProcMemWriteForTarget(&gSB.target, outBoxVA, &outSlotVA, sizeof(outSlotVA))) return NO;
    return ops->sendMsg(ops->ctx, invRet, "setArgument:atIndex:", 2, outBoxVA, 2, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invGet, 0, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invRet, 0, 0, 0, NULL, error);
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
    uint64_t kpBoxVA = SBBumpAlloc(8);
    if (!kpBoxVA) return NO;
    if (!FFProcMemWriteForTarget(&gSB.target, kpBoxVA, &keyPathStr, sizeof(keyPathStr))) return NO;
    if (!ops->sendMsg(ops->ctx, inv, "setArgument:atIndex:", 2, kpBoxVA, 3, 0, 0, NULL, error)) return NO;

    uint64_t invBind = SBCreateInv(ops, invCls, inv, "setArgument:atIndex:", keepAlive, error);
    if (!invBind) return NO;
    uint64_t slotBoxVA = SBBumpAlloc(8);
    uint64_t idxBoxVA  = SBBumpAlloc(8);
    if (!slotBoxVA || !idxBoxVA) return NO;
    uint64_t idx2 = 2;
    if (!FFProcMemWriteForTarget(&gSB.target, slotBoxVA, &slotPtrVA, sizeof(slotPtrVA)) ||
        !FFProcMemWriteForTarget(&gSB.target, idxBoxVA, &idx2, sizeof(idx2))) {
        return NO;
    }
    return ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, slotBoxVA, 2, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, idxBoxVA, 3, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invBind, 0, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, inv, 0, 0, 0, NULL, error);
}

static BOOL SBAppendDoubleLayerKeyPathUpdater(const RCSpringBoardSessionOps *ops,
                                              uint64_t invCls,
                                              uint64_t numCls,
                                              uint64_t tickOps,
                                              uint64_t keepAlive,
                                              uint64_t targetLayer,
                                              uint64_t keyPathStr,
                                              uint64_t doubleSlotVA,
                                              uint64_t scratchNumSlotVA,
                                              NSError **error) {
    uint64_t invNum = SBCreateInv(ops, invCls, numCls, "numberWithDouble:", keepAlive, error);
    if (!invNum) return NO;
    uint64_t invBind = SBCreateInv(ops, invCls, invNum, "setArgument:atIndex:", keepAlive, error);
    uint64_t invRet  = SBCreateInv(ops, invCls, invNum, "getReturnValue:", keepAlive, error);
    if (!invBind || !invRet) return NO;

    uint64_t dblBoxVA = SBBumpAlloc(8);
    uint64_t idx2BoxVA = SBBumpAlloc(8);
    uint64_t scrBoxVA = SBBumpAlloc(8);
    if (!dblBoxVA || !idx2BoxVA || !scrBoxVA) return NO;
    uint64_t idx2 = 2;
    if (!FFProcMemWriteForTarget(&gSB.target, dblBoxVA, &doubleSlotVA, sizeof(doubleSlotVA)) ||
        !FFProcMemWriteForTarget(&gSB.target, idx2BoxVA, &idx2, sizeof(idx2)) ||
        !FFProcMemWriteForTarget(&gSB.target, scrBoxVA, &scratchNumSlotVA, sizeof(scratchNumSlotVA))) {
        return NO;
    }

    if (!ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, dblBoxVA, 2, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, idx2BoxVA, 3, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, invRet, "setArgument:atIndex:", 2, scrBoxVA, 2, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invBind, 0, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invNum, 0, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invRet, 0, 0, 0, NULL, error)) {
        return NO;
    }
    return SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, targetLayer, scratchNumSlotVA, keyPathStr, error);
}

static BOOL SBAppendPanReader(const RCSpringBoardSessionOps *ops,
                              uint64_t invCls,
                              uint64_t tickOps,
                              uint64_t keepAlive,
                              uint64_t panObj,
                              uint64_t refView,
                              uint64_t stateSlotVA,
                              uint64_t ptSlotVA,
                              NSError **error) {
    if (!SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, panObj, "state", stateSlotVA, error)) {
        return NO;
    }
    uint64_t invLoc = SBCreateInv(ops, invCls, panObj, "locationInView:", keepAlive, error);
    if (!invLoc) return NO;
    uint64_t refBoxVA = SBBumpAlloc(8);
    uint64_t ptBoxVA  = SBBumpAlloc(8);
    if (!refBoxVA || !ptBoxVA) return NO;
    if (!FFProcMemWriteForTarget(&gSB.target, refBoxVA, &refView, sizeof(refView)) ||
        !FFProcMemWriteForTarget(&gSB.target, ptBoxVA, &ptSlotVA, sizeof(ptSlotVA))) {
        return NO;
    }
    if (!ops->sendMsg(ops->ctx, invLoc, "setArgument:atIndex:", 2, refBoxVA, 2, 0, 0, NULL, error)) {
        return NO;
    }
    uint64_t invRet = SBCreateInv(ops, invCls, invLoc, "getReturnValue:", keepAlive, error);
    if (!invRet) return NO;
    return ops->sendMsg(ops->ctx, invRet, "setArgument:atIndex:", 2, ptBoxVA, 2, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invLoc, 0, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invRet, 0, 0, 0, NULL, error);
}

#pragma mark - Main Remote Setup Sequence

static BOOL SBRunSetupInSpringBoard(const RCSpringBoardSessionOps *ops,
                                    FFHUDSettings initialSettings,
                                    void (^progress)(float pct, NSString *stage),
                                    void (^logger)(NSString *line),
                                    NSError **error) {
    #define SB_LOG(fmt, ...) do { if (logger) { logger([NSString stringWithFormat:fmt, ##__VA_ARGS__]); usleep(35000); } } while (0)
    #define SB_PROG(pct, st) do { if (progress) progress((pct), (st)); } while (0)

    dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW);
    dlopen("/System/Library/Frameworks/CoreText.framework/CoreText", RTLD_NOW);

    uint64_t difftimeFn            = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "difftime");
    uint64_t atofFn                = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "atof");
    uint64_t memsetFn              = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "memset");
    uint64_t cfNumberCreateFn      = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "CFNumberCreate");
    uint64_t cgColorSpaceCreateFn  = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "CGColorSpaceCreateDeviceRGB");
    uint64_t cgColorSpaceReleaseFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "CGColorSpaceRelease");
    uint64_t cgColorCreateFn       = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "CGColorCreate");
    uint64_t cgColorReleaseFn      = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "CGColorRelease");
    uint64_t ctFontCreateFn        = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "CTFontCreateWithName");
    uint64_t cfRunLoopGetMainFn    = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "CFRunLoopGetMain");
    uint64_t cfRunLoopAddTimerFn   = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "CFRunLoopAddTimer");
    uint64_t mlockFn               = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "mlock");
    void *rlCommonModesSym         = dlsym(RTLD_DEFAULT, "kCFRunLoopCommonModes");
    uint64_t rlCommonModes         = rlCommonModesSym ? *(uint64_t *)rlCommonModesSym : 0;

    uint64_t appCls    = ops->nsClass(ops->ctx, "UIApplication", error);
    uint64_t winCls    = ops->nsClass(ops->ctx, "UIWindow", error);
    uint64_t wsCls     = ops->nsClass(ops->ctx, "UIWindowScene", error);
    uint64_t viewCls   = ops->nsClass(ops->ctx, "UIView", error);
    uint64_t ivCls     = ops->nsClass(ops->ctx, "UIImageView", error);
    uint64_t symCfgCls = ops->nsClass(ops->ctx, "UIImageSymbolConfiguration", error);
    uint64_t btnCls    = ops->nsClass(ops->ctx, "UIButton", error);
    uint64_t lblCls    = ops->nsClass(ops->ctx, "UILabel", error);
    uint64_t sliderCls = ops->nsClass(ops->ctx, "UISlider", error);
    uint64_t colorCls  = ops->nsClass(ops->ctx, "UIColor", error);
    uint64_t imgCls    = ops->nsClass(ops->ctx, "UIImage", error);
    uint64_t dataCls   = ops->nsClass(ops->ctx, "NSData", error);
    uint64_t marrCls   = ops->nsClass(ops->ctx, "NSMutableArray", error);
    uint64_t strCls    = ops->nsClass(ops->ctx, "NSString", error);
    uint64_t numCls    = ops->nsClass(ops->ctx, "NSNumber", error);
    uint64_t panCls    = ops->nsClass(ops->ctx, "UIPanGestureRecognizer", error);
    uint64_t tapCls    = ops->nsClass(ops->ctx, "UITapGestureRecognizer", error);
    uint64_t invCls    = ops->nsClass(ops->ctx, "NSInvocation", error);
    uint64_t timerCls  = ops->nsClass(ops->ctx, "NSTimer", error);
    SB_CHECK(cfNumberCreateFn && cgColorSpaceCreateFn && cgColorCreateFn &&
             appCls && winCls && viewCls && ivCls && btnCls && lblCls && sliderCls &&
             colorCls && imgCls && dataCls && marrCls && strCls && numCls && panCls &&
             tapCls && invCls && timerCls);

    NSMutableDictionary<NSString *, NSNumber *> *numCache = [NSMutableDictionary dictionary];

    // 1. Control arena (8 KB) & permanent retained container
    SB_PROG(0.42f, @"Đang cấp phát bộ nhớ chia sẻ trên SpringBoard...");
    gSB.ctrlVA = SBAllocRemote(ops, kSBCtrlArenaSize, error);
    SB_CHECK(gSB.ctrlVA);
    if (memsetFn) {
        uint64_t margs[3] = {gSB.ctrlVA, 0, kSBCtrlArenaSize};
        SB_CHECK(ops->callFn(ops->ctx, memsetFn, 3, margs, NULL, error));
    }
    if (mlockFn) {
        uint64_t largs[2] = {gSB.ctrlVA, kSBCtrlArenaSize};
        ops->callFn(ops->ctx, mlockFn, 2, largs, NULL, NULL);
    }
    gSB.bumpCursor = kSBCtrlBumpBase;

    uint64_t keepAlive = 0, tickOps = 0, eventQueue = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &keepAlive, error) && keepAlive);
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &tickOps, error) && tickOps);
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &eventQueue, error) && eventQueue);
    SB_CHECK(ops->sendMsg(ops->ctx, keepAlive, "retain", 0, 0, 0, 0, 0, NULL, error));
    SB_CHECK(SBKeep(ops, keepAlive, tickOps, error));
    SB_CHECK(SBKeep(ops, keepAlive, eventQueue, error));

    // Double-buffered 256KB PNG backing buffers (`memset` faults all PTEs cleanly)
    NSData *blankPNG = SBBuildMinimalTransparentPNG();
    gSB.blankPngLen = blankPNG.length <= sizeof(gSB.blankPngBytes) ? blankPNG.length : 0;
    if (gSB.blankPngLen > 0) memcpy(gSB.blankPngBytes, blankPNG.bytes, gSB.blankPngLen);

    for (int i = 0; i < 2; ++i) {
        uint64_t ptr = SBAllocRemote(ops, kSBFrameCapacity, error);
        SB_CHECK(ptr);
        if (memsetFn) {
            uint64_t margs[3] = {ptr, 0, (uint64_t)kSBFrameCapacity};
            SB_CHECK(ops->callFn(ops->ctx, memsetFn, 3, margs, NULL, error));
        }
        if (mlockFn) {
            uint64_t largs[2] = {ptr, (uint64_t)kSBFrameCapacity};
            ops->callFn(ops->ctx, mlockFn, 2, largs, NULL, NULL);
        }
        if (blankPNG.length > 0) {
            SB_CHECK(FFProcMemWriteForTarget(&gSB.target, ptr, blankPNG.bytes, blankPNG.length));
        }
        gSB.frameBytesVA[i] = ptr;
    }
    uint64_t bLen = blankPNG.length;
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufPtr, &gSB.frameBytesVA[0], 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufLen, &bLen, 8));
    gSB.writeSlot = 1;
    SB_LOG(@"[SB] 1/5 Cấp phát RAM chia sẻ & buffer PNG thành công");

    // 2. Active SpringBoard UIWindowScene (prefer windows.firstObject.windowScene just like Demo)
    SB_PROG(0.52f, @"Đang lấy ngữ cảnh cửa sổ SpringBoard...");
    uint64_t app = 0, wins = 0, host = 0, windowScene = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, appCls, "sharedApplication", 0, 0, 0, 0, 0, &app, error) && app);
    ops->sendMsg(ops->ctx, app, "windows", 0, 0, 0, 0, 0, &wins, error);
    if (wins) ops->sendMsg(ops->ctx, wins, "firstObject", 0, 0, 0, 0, 0, &host, error);
    if (host) ops->sendMsg(ops->ctx, host, "windowScene", 0, 0, 0, 0, 0, &windowScene, error);
    if (!windowScene) {
        uint64_t scenesSet = 0, scenes = 0, cnt = 0;
        ops->sendMsg(ops->ctx, app, "connectedScenes", 0, 0, 0, 0, 0, &scenesSet, error);
        if (scenesSet) ops->sendMsg(ops->ctx, scenesSet, "allObjects", 0, 0, 0, 0, 0, &scenes, error);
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
    if (!windowScene) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.SB" code:21
                                            userInfo:@{NSLocalizedDescriptionKey: @"No active UIWindowScene in SpringBoard"}];
        return NO;
    }
    SB_CHECK(SBKeep(ops, keepAlive, windowScene, error));

    // 3. Cached KVC keyPaths, CoreGraphics palette colors, CoreText fonts & strings
    SB_CHECK((gSB.kBW = SBMakeStr(ops, strCls, keepAlive, "bounds.size.width", error)) != 0);
    SB_CHECK((gSB.kBH = SBMakeStr(ops, strCls, keepAlive, "bounds.size.height", error)) != 0);
    SB_CHECK((gSB.kPX = SBMakeStr(ops, strCls, keepAlive, "position.x", error)) != 0);
    SB_CHECK((gSB.kPY = SBMakeStr(ops, strCls, keepAlive, "position.y", error)) != 0);
    SB_CHECK((gSB.kRotZ = SBMakeStr(ops, strCls, keepAlive, "transform.rotation.z", error)) != 0);
    SB_CHECK((gSB.kCornerRadius = SBMakeStr(ops, strCls, keepAlive, "cornerRadius", error)) != 0);
    SB_CHECK((gSB.kBorderWidth  = SBMakeStr(ops, strCls, keepAlive, "borderWidth", error)) != 0);

    uint64_t cgSpace = 0;
    SB_CHECK(ops->callFn(ops->ctx, cgColorSpaceCreateFn, 0, NULL, &cgSpace, error) && cgSpace);

    uint64_t borderCGCol = 0, closeBorderCGCol = 0, pillBorderCGCol = 0;
    uint64_t clearCol    = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.00, 0.00, 0.00, 0.00, keepAlive, NULL, error);
    uint64_t whiteCol    = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.96, 0.98, 1.00, 1.00, keepAlive, NULL, error);
    uint64_t cyanCol     = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.22, 0.74, 0.97, 1.00, keepAlive, NULL, error);
    uint64_t greenCol    = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.16, 0.88, 0.56, 1.00, keepAlive, NULL, error);
    uint64_t grayCol     = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.55, 0.60, 0.68, 1.00, keepAlive, NULL, error);
    uint64_t cardBg      = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.04, 0.06, 0.10, 0.95, keepAlive, NULL, error);
    uint64_t iconBg      = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.04, 0.07, 0.13, 0.93, keepAlive, NULL, error);
    uint64_t rowBgCol    = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 1.00, 1.00, 0.06, keepAlive, NULL, error);
    uint64_t rowOnBgCol  = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.10, 0.78, 0.52, 0.18, keepAlive, NULL, error);
    uint64_t fovCardBg   = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.12, 0.55, 0.88, 0.11, keepAlive, &pillBorderCGCol, error);
    uint64_t borderCol   = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.22, 0.74, 0.97, 0.72, keepAlive, &borderCGCol, error);
    uint64_t dividerCol  = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 1.00, 1.00, 0.10, keepAlive, NULL, error);
    uint64_t closeBg     = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.95, 0.24, 0.30, 0.24, keepAlive, NULL, error);
    uint64_t closeFg     = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 0.38, 0.42, 0.95, keepAlive, &closeBorderCGCol, error);
    uint64_t segTrackBg  = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.02, 0.03, 0.06, 0.85, keepAlive, NULL, error);
    uint64_t presetBg    = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 1.00, 1.00, 0.04, keepAlive, NULL, error);
    uint64_t activeBg    = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.06, 0.65, 0.91, 0.88, keepAlive, NULL, error);
    if (cgColorSpaceReleaseFn) {
        ops->callFn(ops->ctx, cgColorSpaceReleaseFn, 1, &cgSpace, NULL, error);
    }
    SB_CHECK(clearCol && whiteCol && cyanCol && greenCol && grayCol &&
             cardBg && iconBg && rowBgCol && rowOnBgCol && fovCardBg &&
             borderCol && borderCGCol && dividerCol && closeBg && closeFg &&
             segTrackBg && presetBg && activeBg);

    gSB.greenColorVA = greenCol;
    gSB.mutedColorVA = grayCol;
    gSB.tileOnBgVA = rowOnBgCol;
    gSB.tileOffBgVA = rowBgCol;
    gSB.oriIdleColorVA = presetBg;
    gSB.oriActiveColorVA = activeBg;
    SB_CHECK((gSB.onStrVA  = SBMakeStr(ops, strCls, keepAlive, "● BẬT", error)) != 0);
    SB_CHECK((gSB.offStrVA = SBMakeStr(ops, strCls, keepAlive, "○ TẮT", error)) != 0);

    uint64_t fontTitle = SBMakeCTFont(ops, strCls, ctFontCreateFn, difftimeFn, keepAlive, "HelveticaNeue-Bold", 15, error);
    uint64_t fontSmall = SBMakeCTFont(ops, strCls, ctFontCreateFn, difftimeFn, keepAlive, "HelveticaNeue-Medium", 12, error);
    uint64_t fontTiny  = SBMakeCTFont(ops, strCls, ctFontCreateFn, difftimeFn, keepAlive, "HelveticaNeue-Medium", 10, error);

    CGFloat portW = gSB.portraitBounds.width;
    CGFloat portH = gSB.portraitBounds.height;

    // 4. Full-screen ESP Overlay UIWindow + UIImageView (strictly non-hit-testable in both UIKit & WindowServer)
    uint64_t overlayWin = 0, overlayIV = 0, testBanner = 0, testLbl = 0;
    uint64_t allowsHitSel = ops->sel(ops->ctx, "setAllowsHitTesting:");

    SB_CHECK(ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &overlayWin, error) && overlayWin);
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &overlayWin, error) && overlayWin);
    SB_CHECK(SBKeep(ops, keepAlive, overlayWin, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setClipsToBounds:", 1, 0, 0, 0, 0, NULL, error));
    ops->sendMsg(ops->ctx, overlayWin, "setAutoresizingMask:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetWindowLevel(ops, overlayWin, difftimeFn, 1000000, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, overlayWin, cfNumberCreateFn, keepAlive, numCache, portW * 0.5, portH * 0.5, portW, portH, error));

    SB_CHECK(ops->sendMsg(ops->ctx, ivCls, "new", 0, 0, 0, 0, 0, &overlayIV, error) && overlayIV);
    SB_CHECK(SBKeep(ops, keepAlive, overlayIV, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayIV, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayIV, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error));
    ops->sendMsg(ops->ctx, overlayIV, "setContentMode:", 1, (uint64_t)UIViewContentModeScaleToFill, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, overlayIV, cfNumberCreateFn, keepAlive, numCache, portW * 0.5, portH * 0.5, portW, portH, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "addSubview:", 1, overlayIV, 0, 0, 0, NULL, error));

    // Direct native subview on overlayWin for 100% display verification
    uint64_t testBgCG = 0;
    uint64_t testBgCol = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.04, 0.14, 0.10, 0.85, keepAlive, NULL, error);
    (void)testBgCG;
    uint64_t cgSpace2 = 0, greenBorderCG = 0;
    if (ops->callFn(ops->ctx, cgColorSpaceCreateFn, 0, NULL, &cgSpace2, error) && cgSpace2) {
        SBMakeColorRGBA(ops, colorCls, cgSpace2, cgColorCreateFn, cgColorReleaseFn, 0.18, 0.96, 0.52, 0.95, keepAlive, &greenBorderCG, error);
        if (cgColorSpaceReleaseFn) ops->callFn(ops->ctx, cgColorSpaceReleaseFn, 1, &cgSpace2, NULL, error);
    }
    SB_CHECK(ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &testBanner, error) && testBanner);
    SB_CHECK(SBKeep(ops, keepAlive, testBanner, error));
    SB_CHECK(ops->sendMsg(ops->ctx, testBanner, "setBackgroundColor:", 1, testBgCol ?: cardBg, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, testBanner, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, testBanner, cfNumberCreateFn, keepAlive, numCache, portW * 0.5, 160.0, 214.0, 26.0, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, testBanner, cfNumberCreateFn, keepAlive, numCache, 8.0, 1.5, greenBorderCG ?: borderCGCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &testLbl, error) && testLbl);
    SB_CHECK(SBKeep(ops, keepAlive, testLbl, error));
    SB_CHECK(ops->sendMsg(ops->ctx, testLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, "DIRECT OVERLAY OK", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, testLbl, "setTextColor:", 1, greenCol, 0, 0, 0, NULL, error));
    ops->sendMsg(ops->ctx, testLbl, "setTextAlignment:", 1, 1, 0, 0, 0, NULL, error);
    if (fontSmall) ops->sendMsg(ops->ctx, testLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, testLbl, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, testLbl, cfNumberCreateFn, keepAlive, numCache, 107.0, 13.0, 204.0, 20.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, testBanner, "addSubview:", 1, testLbl, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "addSubview:", 1, testBanner, 0, 0, 0, NULL, error));

    gSB.overlayWinVA = overlayWin;
    gSB.overlayIVVA = overlayIV;
    gSB.testBannerVA = testBanner;

    if (allowsHitSel) {
        uint64_t ovWinLayer = 0, ovIVLayer = 0, ovTestLayer = 0, hasAllows = 0;
        if (ops->sendMsg(ops->ctx, overlayWin, "layer", 0, 0, 0, 0, 0, &ovWinLayer, error) && ovWinLayer) {
            if (ops->sendMsg(ops->ctx, ovWinLayer, "respondsToSelector:", 1, allowsHitSel, 0, 0, 0, &hasAllows, error) && (hasAllows & 0xff)) {
                ops->sendMsg(ops->ctx, ovWinLayer, "setAllowsHitTesting:", 1, 0, 0, 0, 0, NULL, error);
            }
        }
        if (ops->sendMsg(ops->ctx, overlayIV, "layer", 0, 0, 0, 0, 0, &ovIVLayer, error) && ovIVLayer) {
            hasAllows = 0;
            if (ops->sendMsg(ops->ctx, ovIVLayer, "respondsToSelector:", 1, allowsHitSel, 0, 0, 0, &hasAllows, error) && (hasAllows & 0xff)) {
                ops->sendMsg(ops->ctx, ovIVLayer, "setAllowsHitTesting:", 1, 0, 0, 0, 0, NULL, error);
            }
        }
        if (ops->sendMsg(ops->ctx, testBanner, "layer", 0, 0, 0, 0, 0, &ovTestLayer, error) && ovTestLayer) {
            hasAllows = 0;
            if (ops->sendMsg(ops->ctx, ovTestLayer, "respondsToSelector:", 1, allowsHitSel, 0, 0, 0, &hasAllows, error) && (hasAllows & 0xff)) {
                ops->sendMsg(ops->ctx, ovTestLayer, "setAllowsHitTesting:", 1, 0, 0, 0, 0, NULL, error);
            }
        }
    }

    SB_LOG(@"[SB] 2/5 Đã tạo Overlay ESP nền trên SpringBoard (xuyên chạm)");
    if (ops->phasePause) SB_CHECK(ops->phasePause(ops->ctx, @"astra-phase-1", error));

    // 5. 56x56 Floating Orb UIWindow (bounded clipsToBounds + tap/pan recognizers)
    SB_PROG(0.64f, @"Đang tạo Icon tròn nổi có kéo thả trên SpringBoard...");
    uint64_t iconWin = 0, iconCard = 0, iconIV = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &iconWin, error) && iconWin);
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &iconWin, error) && iconWin);
    SB_CHECK(SBKeep(ops, keepAlive, iconWin, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "setUserInteractionEnabled:", 1, 1, 0, 0, 0, NULL, error));
    ops->sendMsg(ops->ctx, iconWin, "setAutoresizingMask:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "setClipsToBounds:", 1, 1, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetWindowLevel(ops, iconWin, difftimeFn, 1000002, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, iconWin, cfNumberCreateFn, keepAlive, numCache, 44.0, 120.0, 56.0, 56.0, error));

    SB_CHECK(ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &iconCard, error) && iconCard);
    SB_CHECK(SBKeep(ops, keepAlive, iconCard, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconCard, "setBackgroundColor:", 1, iconBg, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, iconCard, cfNumberCreateFn, keepAlive, numCache, 28.0, 28.0, 56.0, 56.0, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, iconCard, cfNumberCreateFn, keepAlive, numCache, 28.0, 1.6, borderCGCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "addSubview:", 1, iconCard, 0, 0, 0, NULL, error));

    uint64_t scopeName = SBMakeStr(ops, strCls, keepAlive, "scope", error);
    uint64_t symCfg = 0, orbImg = 0;
    if (symCfgCls && difftimeFn) {
        uint64_t dargs[2] = {26, 0};
        if (ops->callFn(ops->ctx, difftimeFn, 2, dargs, NULL, error)) {
            ops->sendMsg(ops->ctx, symCfgCls, "configurationWithPointSize:", 0, 0, 0, 0, 0, &symCfg, error);
            if (symCfg) SBKeep(ops, keepAlive, symCfg, error);
        }
    }
    if (scopeName) {
        if (symCfg) {
            ops->sendMsg(ops->ctx, imgCls, "systemImageNamed:withConfiguration:", 2, scopeName, symCfg, 0, 0, &orbImg, error);
        }
        if (!orbImg) {
            ops->sendMsg(ops->ctx, imgCls, "systemImageNamed:", 1, scopeName, 0, 0, 0, &orbImg, error);
        }
        if (orbImg) SBKeep(ops, keepAlive, orbImg, error);
    }

    SB_CHECK(ops->sendMsg(ops->ctx, ivCls, "new", 0, 0, 0, 0, 0, &iconIV, error) && iconIV);
    if (orbImg) {
        ops->sendMsg(ops->ctx, iconIV, "setImage:", 1, orbImg, 0, 0, 0, NULL, error);
    }
    ops->sendMsg(ops->ctx, iconIV, "setTintColor:", 1, cyanCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, iconIV, "setContentMode:", 1, (uint64_t)UIViewContentModeCenter, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, iconIV, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, iconIV, cfNumberCreateFn, keepAlive, numCache, 28.0, 28.0, 50.0, 50.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconCard, "addSubview:", 1, iconIV, 0, 0, 0, NULL, error));

    uint64_t addObjSel = ops->sel(ops->ctx, "addObject:");
    uint64_t hashSel   = ops->sel(ops->ctx, "hash");
    SB_CHECK(addObjSel != 0 && hashSel != 0);
    ops->sendMsg(ops->ctx, iconCard, "setUserInteractionEnabled:", 1, 1, 0, 0, 0, NULL, error);

    uint64_t tapIcon = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, tapCls, "alloc", 0, 0, 0, 0, 0, &tapIcon, error) && tapIcon);
    SB_CHECK(ops->sendMsg(ops->ctx, tapIcon, "initWithTarget:action:", 2, eventQueue, addObjSel, 0, 0, &tapIcon, error) && tapIcon);
    SB_CHECK(SBKeep(ops, keepAlive, tapIcon, error));
    ops->sendMsg(ops->ctx, tapIcon, "setCancelsTouchesInView:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, iconCard, "addGestureRecognizer:", 1, tapIcon, 0, 0, 0, NULL, error));
    gSB.iconTapVA = tapIcon;

    uint64_t panIcon = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, panCls, "alloc", 0, 0, 0, 0, 0, &panIcon, error) && panIcon);
    SB_CHECK(ops->sendMsg(ops->ctx, panIcon, "initWithTarget:action:", 2, keepAlive, hashSel, 0, 0, &panIcon, error) && panIcon);
    SB_CHECK(SBKeep(ops, keepAlive, panIcon, error));
    ops->sendMsg(ops->ctx, panIcon, "setCancelsTouchesInView:", 1, 1, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, iconCard, "addGestureRecognizer:", 1, panIcon, 0, 0, 0, NULL, error));
    SB_LOG(@"[SB] 3/5 Đã dựng Icon tròn nổi + kéo thả");

    // 6. Interactive Draggable Menu UIWindow + Sleek Obsidian-Glass Card (376 x 384 — fits cleanly in landscape!)
    SB_PROG(0.75f, @"Đang dựng bảng Menu kéo thả ESP, Aimbot & Cam Xa...");
    const double menuW = 376.0;
    const double menuH = 384.0;
    uint64_t menuWin = 0, menuCard = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &menuWin, error) && menuWin);
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &menuWin, error) && menuWin);
    SB_CHECK(SBKeep(ops, keepAlive, menuWin, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "setUserInteractionEnabled:", 1, 1, 0, 0, 0, NULL, error));
    ops->sendMsg(ops->ctx, menuWin, "setAutoresizingMask:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "setClipsToBounds:", 1, 1, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetWindowLevel(ops, menuWin, difftimeFn, 1000004, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, menuWin, cfNumberCreateFn, keepAlive, numCache, portW * 0.5, portH * 0.5, menuW, menuH, error));

    SB_CHECK(ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &menuCard, error) && menuCard);
    SB_CHECK(SBKeep(ops, keepAlive, menuCard, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "setBackgroundColor:", 1, cardBg, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, menuCard, cfNumberCreateFn, keepAlive, numCache, menuW * 0.5, menuH * 0.5, menuW, menuH, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, menuCard, cfNumberCreateFn, keepAlive, numCache, 22.0, 1.35, borderCGCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, menuCard, 0, 0, 0, NULL, error));

    uint64_t panMenu = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, panCls, "alloc", 0, 0, 0, 0, 0, &panMenu, error) && panMenu);
    SB_CHECK(ops->sendMsg(ops->ctx, panMenu, "initWithTarget:action:", 2, keepAlive, hashSel, 0, 0, &panMenu, error) && panMenu);
    SB_CHECK(SBKeep(ops, keepAlive, panMenu, error));
    ops->sendMsg(ops->ctx, panMenu, "setCancelsTouchesInView:", 1, 1, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addGestureRecognizer:", 1, panMenu, 0, 0, 0, NULL, error));

    // Top drag handle pill indicator
    uint64_t dragPill = 0;
    if (ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &dragPill, error) && dragPill) {
        ops->sendMsg(ops->ctx, dragPill, "setBackgroundColor:", 1, borderCol, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, dragPill, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, dragPill, cfNumberCreateFn, keepAlive, numCache, menuW * 0.5, 7.0, 44.0, 3.0, error);
        SBSetViewCornerAndBorder(ops, dragPill, cfNumberCreateFn, keepAlive, numCache, 1.5, 0.0, 0, error);
        ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, dragPill, 0, 0, 0, NULL, error);
    }

    // Glowing cyan accent dot + ASTRA HUD title + FF VN badge
    uint64_t accentDot = 0, ffBadge = 0, hdrDivider = 0;
    if (ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &accentDot, error) && accentDot) {
        ops->sendMsg(ops->ctx, accentDot, "setBackgroundColor:", 1, cyanCol, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, accentDot, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, accentDot, cfNumberCreateFn, keepAlive, numCache, 21.0, 22.0, 8.0, 8.0, error);
        SBSetViewCornerAndBorder(ops, accentDot, cfNumberCreateFn, keepAlive, numCache, 4.0, 0.0, 0, error);
        ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, accentDot, 0, 0, 0, NULL, error);
    }

    uint64_t titleLbl = 0, statusLbl = 0, closeBtn = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &titleLbl, error) && titleLbl);
    SB_CHECK(ops->sendMsg(ops->ctx, titleLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, "ASTRA HUD", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, titleLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error));
    if (fontTitle) ops->sendMsg(ops->ctx, titleLbl, "setFont:", 1, fontTitle, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, titleLbl, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, titleLbl, cfNumberCreateFn, keepAlive, numCache, 82.0, 22.0, 102.0, 18.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, titleLbl, 0, 0, 0, NULL, error));

    if (ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &ffBadge, error) && ffBadge) {
        ops->sendMsg(ops->ctx, ffBadge, "setText:", 1, SBMakeStr(ops, strCls, 0, "FF VN", error), 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, ffBadge, "setTextColor:", 1, cyanCol, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, ffBadge, "setBackgroundColor:", 1, fovCardBg, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, ffBadge, "setTextAlignment:", 1, 1, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, ffBadge, "setClipsToBounds:", 1, 1, 0, 0, 0, NULL, error);
        if (fontTiny) ops->sendMsg(ops->ctx, ffBadge, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, ffBadge, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, ffBadge, cfNumberCreateFn, keepAlive, numCache, 152.0, 22.0, 44.0, 16.0, error);
        SBSetViewCornerAndBorder(ops, ffBadge, cfNumberCreateFn, keepAlive, numCache, 8.0, 0.8, pillBorderCGCol, error);
        ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, ffBadge, 0, 0, 0, NULL, error);
    }

    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &statusLbl, error) && statusLbl);
    SB_CHECK(SBKeep(ops, keepAlive, statusLbl, error));
    SB_CHECK(ops->sendMsg(ops->ctx, statusLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, "Chờ mở Free Fire VN...", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, statusLbl, "setTextColor:", 1, cyanCol, 0, 0, 0, NULL, error));
    if (fontTiny) ops->sendMsg(ops->ctx, statusLbl, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, statusLbl, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, statusLbl, cfNumberCreateFn, keepAlive, numCache, 156.0, 38.0, 280.0, 14.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, statusLbl, 0, 0, 0, NULL, error));

    // Sleek circular close button (✕)
    SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "new", 0, 0, 0, 0, 0, &closeBtn, error) && closeBtn);
    SB_CHECK(SBKeep(ops, keepAlive, closeBtn, error));
    SB_CHECK(ops->sendMsg(ops->ctx, closeBtn, "setBackgroundColor:", 1, closeBg, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, closeBtn, "setTitle:forState:", 2, SBMakeStr(ops, strCls, 0, "✕", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, closeBtn, "setTitleColor:forState:", 2, closeFg, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, closeBtn, cfNumberCreateFn, keepAlive, numCache, menuW - 26.0, 25.0, 26.0, 26.0, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, closeBtn, cfNumberCreateFn, keepAlive, numCache, 13.0, 1.0, closeBorderCGCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, closeBtn, "addTarget:action:forControlEvents:", 3,
                          eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, closeBtn, 0, 0, 0, NULL, error));
    gSB.closeBtnVA = closeBtn;

    if (ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &hdrDivider, error) && hdrDivider) {
        ops->sendMsg(ops->ctx, hdrDivider, "setBackgroundColor:", 1, dividerCol, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, hdrDivider, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, hdrDivider, cfNumberCreateFn, keepAlive, numCache, menuW * 0.5, 48.0, menuW - 32.0, 1.0, error);
        ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, hdrDivider, 0, 0, 0, NULL, error);
    }

    // 7. 2x4 ESP Toggle Grid (8 ESP tiles with active-state highlight + 9th toggle inside FOV card)
    static const char *kRowLabels[8] = {
        "Bật ESP",
        "Hiện Bot",
        "Đường Kẻ",
        "Khung 2D",
        "Thanh Máu",
        "Tên Player",
        "Khoảng Cách",
        "Xương",
    };
    BOOL initVals[11] = {
        initialSettings.espEnabled,
        initialSettings.showBots,
        initialSettings.showLine,
        initialSettings.showBox,
        initialSettings.showHP,
        initialSettings.showName,
        initialSettings.showDistance,
        initialSettings.showSkeleton,
        initialSettings.wideCamEnabled,
        initialSettings.aimEnabled,
        initialSettings.showAimFov,
    };

    uint64_t badgeLblVA[11] = {0};
    for (int i = 0; i < 8; ++i) {
        int col = i % 2;
        int row = i / 2;
        double cx = col == 0 ? 100.0 : 276.0;
        double cy = 66.0 + row * 31.0;

        uint64_t rowBtn = 0, nameLbl = 0, badgeLbl = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "new", 0, 0, 0, 0, 0, &rowBtn, error) && rowBtn);
        SB_CHECK(SBKeep(ops, keepAlive, rowBtn, error));
        SB_CHECK(ops->sendMsg(ops->ctx, rowBtn, "setBackgroundColor:", 1, initVals[i] ? rowOnBgCol : rowBgCol, 0, 0, 0, NULL, error));
        SB_CHECK(SBSetLayerBoundsAndPos(ops, rowBtn, cfNumberCreateFn, keepAlive, numCache, cx, cy, 168.0, 27.0, error));
        SB_CHECK(SBSetViewCornerAndBorder(ops, rowBtn, cfNumberCreateFn, keepAlive, numCache, 9.0, 0.7, pillBorderCGCol, error));
        SB_CHECK(ops->sendMsg(ops->ctx, rowBtn, "addTarget:action:forControlEvents:", 3,
                              eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, rowBtn, 0, 0, 0, NULL, error));
        gSB.toggleBtnVA[i] = rowBtn;

        SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &nameLbl, error) && nameLbl);
        SB_CHECK(ops->sendMsg(ops->ctx, nameLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, kRowLabels[i], error), 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, nameLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error));
        if (fontSmall) ops->sendMsg(ops->ctx, nameLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, nameLbl, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SB_CHECK(SBSetLayerBoundsAndPos(ops, nameLbl, cfNumberCreateFn, keepAlive, numCache, 60.0, 13.5, 102.0, 18.0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, rowBtn, "addSubview:", 1, nameLbl, 0, 0, 0, NULL, error));

        SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &badgeLbl, error) && badgeLbl);
        SB_CHECK(SBKeep(ops, keepAlive, badgeLbl, error));
        ops->sendMsg(ops->ctx, badgeLbl, "setTextAlignment:", 1, 2, 0, 0, 0, NULL, error);
        SB_CHECK(ops->sendMsg(ops->ctx, badgeLbl, "setText:", 1, initVals[i] ? gSB.onStrVA : gSB.offStrVA, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, badgeLbl, "setTextColor:", 1, initVals[i] ? greenCol : grayCol, 0, 0, 0, NULL, error));
        if (fontTiny) ops->sendMsg(ops->ctx, badgeLbl, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, badgeLbl, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SB_CHECK(SBSetLayerBoundsAndPos(ops, badgeLbl, cfNumberCreateFn, keepAlive, numCache, 138.0, 13.5, 44.0, 16.0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, rowBtn, "addSubview:", 1, badgeLbl, 0, 0, 0, NULL, error));
        badgeLblVA[i] = badgeLbl;

        uint64_t sPtr = initVals[i] ? gSB.onStrVA : gSB.offStrVA;
        uint64_t cPtr = initVals[i] ? gSB.greenColorVA : gSB.mutedColorVA;
        uint64_t bgPtr = initVals[i] ? gSB.tileOnBgVA : gSB.tileOffBgVA;
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeStrBase + i * 8, &sPtr, 8));
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeColorBase + i * 8, &cPtr, 8));
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTileBgBase + i * 8, &bgPtr, 8));

        if (i == 3 && ops->phasePause) {
            SB_CHECK(ops->phasePause(ops->ctx, @"astra-phase-2", error));
        }
    }

    // 7b. Aimbot Control Card (Aimbot + FOV Circle + Radius Slider + Bone & Trigger Taskbars)
    uint64_t setFontSel = ops->sel(ops->ctx, "setFont:");
    uint64_t aimCard = 0, aimFovTitleLbl = 0, aimFovValLbl = 0, aimFovSlider = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &aimCard, error) && aimCard);
    SB_CHECK(ops->sendMsg(ops->ctx, aimCard, "setBackgroundColor:", 1, fovCardBg, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, aimCard, cfNumberCreateFn, keepAlive, numCache, menuW * 0.5, 234.0, menuW - 32.0, 114.0, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, aimCard, cfNumberCreateFn, keepAlive, numCache, 12.0, 0.9, pillBorderCGCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, aimCard, 0, 0, 0, NULL, error));

    static const char *kAimRowLabels[2] = {"Aimbot", "Vòng FOV"};
    for (int k = 0; k < 2; ++k) {
        int ti = 9 + k;
        double ax = (k == 0) ? 86.0 : 258.0;
        uint64_t abtn = 0, anm = 0, abdg = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "new", 0, 0, 0, 0, 0, &abtn, error) && abtn);
        SB_CHECK(SBKeep(ops, keepAlive, abtn, error));
        SB_CHECK(ops->sendMsg(ops->ctx, abtn, "setBackgroundColor:", 1, initVals[ti] ? rowOnBgCol : rowBgCol, 0, 0, 0, NULL, error));
        SB_CHECK(SBSetLayerBoundsAndPos(ops, abtn, cfNumberCreateFn, keepAlive, numCache, ax, 16.0, 158.0, 24.0, error));
        SB_CHECK(SBSetViewCornerAndBorder(ops, abtn, cfNumberCreateFn, keepAlive, numCache, 8.5, 0.7, pillBorderCGCol, error));
        SB_CHECK(ops->sendMsg(ops->ctx, abtn, "addTarget:action:forControlEvents:", 3,
                              eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, aimCard, "addSubview:", 1, abtn, 0, 0, 0, NULL, error));
        gSB.toggleBtnVA[ti] = abtn;

        SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &anm, error) && anm);
        SB_CHECK(ops->sendMsg(ops->ctx, anm, "setText:", 1, SBMakeStr(ops, strCls, 0, kAimRowLabels[k], error), 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, anm, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error));
        if (fontSmall) ops->sendMsg(ops->ctx, anm, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, anm, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SB_CHECK(SBSetLayerBoundsAndPos(ops, anm, cfNumberCreateFn, keepAlive, numCache, 54.0, 12.0, 92.0, 16.0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, abtn, "addSubview:", 1, anm, 0, 0, 0, NULL, error));

        SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &abdg, error) && abdg);
        SB_CHECK(SBKeep(ops, keepAlive, abdg, error));
        ops->sendMsg(ops->ctx, abdg, "setTextAlignment:", 1, 2, 0, 0, 0, NULL, error);
        SB_CHECK(ops->sendMsg(ops->ctx, abdg, "setText:", 1, initVals[ti] ? gSB.onStrVA : gSB.offStrVA, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, abdg, "setTextColor:", 1, initVals[ti] ? greenCol : grayCol, 0, 0, 0, NULL, error));
        if (fontTiny) ops->sendMsg(ops->ctx, abdg, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, abdg, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SB_CHECK(SBSetLayerBoundsAndPos(ops, abdg, cfNumberCreateFn, keepAlive, numCache, 128.0, 12.0, 44.0, 15.0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, abtn, "addSubview:", 1, abdg, 0, 0, 0, NULL, error));
        badgeLblVA[ti] = abdg;

        uint64_t sPtr = initVals[ti] ? gSB.onStrVA : gSB.offStrVA;
        uint64_t cPtr = initVals[ti] ? gSB.greenColorVA : gSB.mutedColorVA;
        uint64_t bgPtr = initVals[ti] ? gSB.tileOnBgVA : gSB.tileOffBgVA;
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + (k == 0 ? kSBCtrlAimBadgeStr : kSBCtrlFovCircBadgeStr), &sPtr, 8));
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + (k == 0 ? kSBCtrlAimBadgeCol : kSBCtrlFovCircBadgeCol), &cPtr, 8));
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTileBgBase + (uint64_t)ti * 8, &bgPtr, 8));
    }

    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &aimFovTitleLbl, error) && aimFovTitleLbl);
    SB_CHECK(ops->sendMsg(ops->ctx, aimFovTitleLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, "Cỡ Vòng Aim FOV", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, aimFovTitleLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error));
    if (fontTiny) ops->sendMsg(ops->ctx, aimFovTitleLbl, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, aimFovTitleLbl, cfNumberCreateFn, keepAlive, numCache, 72.0, 36.0, 126.0, 14.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, aimCard, "addSubview:", 1, aimFovTitleLbl, 0, 0, 0, NULL, error));

    char aimFovInitBuf[32];
    snprintf(aimFovInitBuf, sizeof(aimFovInitBuf), "%.0f px", initialSettings.aimFovRadius);
    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &aimFovValLbl, error) && aimFovValLbl);
    SB_CHECK(SBKeep(ops, keepAlive, aimFovValLbl, error));
    SB_CHECK(ops->sendMsg(ops->ctx, aimFovValLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, aimFovInitBuf, error), 0, 0, 0, NULL, error));
    ops->sendMsg(ops->ctx, aimFovValLbl, "setTextAlignment:", 1, 2, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, aimFovValLbl, "setTextColor:", 1, cyanCol, 0, 0, 0, NULL, error));
    if (fontTiny) ops->sendMsg(ops->ctx, aimFovValLbl, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, aimFovValLbl, cfNumberCreateFn, keepAlive, numCache, 294.0, 36.0, 76.0, 14.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, aimCard, "addSubview:", 1, aimFovValLbl, 0, 0, 0, NULL, error));

    SB_CHECK(ops->sendMsg(ops->ctx, sliderCls, "new", 0, 0, 0, 0, 0, &aimFovSlider, error) && aimFovSlider);
    SB_CHECK(SBKeep(ops, keepAlive, aimFovSlider, error));
    ops->sendMsg(ops->ctx, aimFovSlider, "setMinimumTrackTintColor:", 1, cyanCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, aimFovSlider, "setContinuous:", 1, 1, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, aimFovSlider, "setValue:forKey:", 2,
                          SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, 40.0, error),
                          SBMakeStr(ops, strCls, 0, "minimumValue", error), 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, aimFovSlider, "setValue:forKey:", 2,
                          SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, 260.0, error),
                          SBMakeStr(ops, strCls, 0, "maximumValue", error), 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, aimFovSlider, "setValue:forKey:", 2,
                          SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, initialSettings.aimFovRadius, error),
                          SBMakeStr(ops, strCls, 0, "value", error), 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, aimFovSlider, cfNumberCreateFn, keepAlive, numCache, (menuW - 32.0) * 0.5, 54.0, menuW - 56.0, 20.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, aimCard, "addSubview:", 1, aimFovSlider, 0, 0, 0, NULL, error));

    // Aim Bone Taskbar: Đầu | Cổ | Bụng
    static const char *kBoneTitles[3] = {"Đầu", "Cổ", "Bụng"};
    for (int i = 0; i < 3; ++i) {
        uint64_t b = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "new", 0, 0, 0, 0, 0, &b, error) && b);
        SB_CHECK(SBKeep(ops, keepAlive, b, error));
        uint64_t col = (initialSettings.aimBone == i) ? activeBg : presetBg;
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setBackgroundColor:", 1, col, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitle:forState:", 2, SBMakeStr(ops, strCls, 0, kBoneTitles[i], error), 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitleColor:forState:", 2, whiteCol, 0, 0, 0, NULL, error));
        if (fontTiny && setFontSel) {
            uint64_t hasSetFont = 0;
            if (ops->sendMsg(ops->ctx, b, "respondsToSelector:", 1, setFontSel, 0, 0, 0, &hasSetFont, error) && (hasSetFont & 0xff)) {
                ops->sendMsg(ops->ctx, b, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
            }
        }
        SB_CHECK(SBSetLayerBoundsAndPos(ops, b, cfNumberCreateFn, keepAlive, numCache, 61.0 + i * 111.0, 78.0, 105.0, 20.0, error));
        SB_CHECK(SBSetViewCornerAndBorder(ops, b, cfNumberCreateFn, keepAlive, numCache, 7.5, 0.0, 0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "addTarget:action:forControlEvents:", 3,
                              eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, aimCard, "addSubview:", 1, b, 0, 0, 0, NULL, error));
        gSB.boneBtnVA[i] = b;
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBoneColBase + (uint64_t)i * 8, &col, 8));
    }

    // Aim Trigger Mode Taskbar: Luôn | Bắn | Ngắm | Bắn+Ngắm (default 3)
    static const char *kModeTitles[4] = {"Luôn", "Bắn", "Ngắm", "Bắn+Ngắm"};
    for (int i = 0; i < 4; ++i) {
        uint64_t b = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "new", 0, 0, 0, 0, 0, &b, error) && b);
        SB_CHECK(SBKeep(ops, keepAlive, b, error));
        uint64_t col = (initialSettings.aimTrigger == i) ? activeBg : presetBg;
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setBackgroundColor:", 1, col, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitle:forState:", 2, SBMakeStr(ops, strCls, 0, kModeTitles[i], error), 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitleColor:forState:", 2, whiteCol, 0, 0, 0, NULL, error));
        if (fontTiny && setFontSel) {
            uint64_t hasSetFont = 0;
            if (ops->sendMsg(ops->ctx, b, "respondsToSelector:", 1, setFontSel, 0, 0, 0, &hasSetFont, error) && (hasSetFont & 0xff)) {
                ops->sendMsg(ops->ctx, b, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
            }
        }
        SB_CHECK(SBSetLayerBoundsAndPos(ops, b, cfNumberCreateFn, keepAlive, numCache, 47.0 + i * 83.0, 101.0, 79.0, 20.0, error));
        SB_CHECK(SBSetViewCornerAndBorder(ops, b, cfNumberCreateFn, keepAlive, numCache, 7.5, 0.0, 0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "addTarget:action:forControlEvents:", 3,
                              eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, aimCard, "addSubview:", 1, b, 0, 0, 0, NULL, error));
        gSB.modeBtnVA[i] = b;
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlModeColBase + (uint64_t)i * 8, &col, 8));
    }

    // 8. Dedicated Wide-Cam FOV Card (integrated Cam Xa toggle + live FOV readout + slider)
    SB_PROG(0.84f, @"Đang tạo thanh kéo Cam Xa (FOV)...");
    uint64_t fovCard = 0, fovTitleLbl = 0, fovValLbl = 0, fovSlider = 0, camToggleBtn = 0, camBadgeLbl = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &fovCard, error) && fovCard);
    SB_CHECK(ops->sendMsg(ops->ctx, fovCard, "setBackgroundColor:", 1, fovCardBg, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, fovCard, cfNumberCreateFn, keepAlive, numCache, menuW * 0.5, 321.0, menuW - 32.0, 50.0, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, fovCard, cfNumberCreateFn, keepAlive, numCache, 13.0, 0.9, pillBorderCGCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, fovCard, 0, 0, 0, NULL, error));

    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &fovTitleLbl, error) && fovTitleLbl);
    SB_CHECK(ops->sendMsg(ops->ctx, fovTitleLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, "Cam Xa (FOV)", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovTitleLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error));
    if (fontSmall) ops->sendMsg(ops->ctx, fovTitleLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, fovTitleLbl, cfNumberCreateFn, keepAlive, numCache, 62.0, 17.0, 100.0, 18.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, fovTitleLbl, 0, 0, 0, NULL, error));

    char fovInitBuf[32];
    snprintf(fovInitBuf, sizeof(fovInitBuf), "FOV: %.0f°", initialSettings.wideCamFOV);
    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &fovValLbl, error) && fovValLbl);
    SB_CHECK(SBKeep(ops, keepAlive, fovValLbl, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovValLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, fovInitBuf, error), 0, 0, 0, NULL, error));
    ops->sendMsg(ops->ctx, fovValLbl, "setTextAlignment:", 1, 2, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, fovValLbl, "setTextColor:", 1, cyanCol, 0, 0, 0, NULL, error));
    if (fontSmall) ops->sendMsg(ops->ctx, fovValLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, fovValLbl, cfNumberCreateFn, keepAlive, numCache, 214.0, 17.0, 74.0, 18.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, fovValLbl, 0, 0, 0, NULL, error));

    // Integrated Cam Xa ON/OFF pill button (toggleBtnVA[8])
    SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "new", 0, 0, 0, 0, 0, &camToggleBtn, error) && camToggleBtn);
    SB_CHECK(SBKeep(ops, keepAlive, camToggleBtn, error));
    SB_CHECK(ops->sendMsg(ops->ctx, camToggleBtn, "setBackgroundColor:", 1, initVals[8] ? rowOnBgCol : rowBgCol, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, camToggleBtn, cfNumberCreateFn, keepAlive, numCache, 294.0, 17.0, 66.0, 22.0, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, camToggleBtn, cfNumberCreateFn, keepAlive, numCache, 11.0, 0.8, pillBorderCGCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, camToggleBtn, "addTarget:action:forControlEvents:", 3,
                          eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, camToggleBtn, 0, 0, 0, NULL, error));
    gSB.toggleBtnVA[8] = camToggleBtn;

    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &camBadgeLbl, error) && camBadgeLbl);
    SB_CHECK(SBKeep(ops, keepAlive, camBadgeLbl, error));
    ops->sendMsg(ops->ctx, camBadgeLbl, "setTextAlignment:", 1, 1, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, camBadgeLbl, "setText:", 1, initVals[8] ? gSB.onStrVA : gSB.offStrVA, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, camBadgeLbl, "setTextColor:", 1, initVals[8] ? greenCol : grayCol, 0, 0, 0, NULL, error));
    if (fontTiny) ops->sendMsg(ops->ctx, camBadgeLbl, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, camBadgeLbl, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, camBadgeLbl, cfNumberCreateFn, keepAlive, numCache, 33.0, 11.0, 62.0, 18.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, camToggleBtn, "addSubview:", 1, camBadgeLbl, 0, 0, 0, NULL, error));
    badgeLblVA[8] = camBadgeLbl;
    {
        uint64_t sPtr = initVals[8] ? gSB.onStrVA : gSB.offStrVA;
        uint64_t cPtr = initVals[8] ? gSB.greenColorVA : gSB.mutedColorVA;
        uint64_t bgPtr = initVals[8] ? gSB.tileOnBgVA : gSB.tileOffBgVA;
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlCamBadgeStr, &sPtr, 8));
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlCamBadgeCol, &cPtr, 8));
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTileBgBase + 8 * 8, &bgPtr, 8));
    }

    SB_CHECK(ops->sendMsg(ops->ctx, sliderCls, "new", 0, 0, 0, 0, 0, &fovSlider, error) && fovSlider);
    SB_CHECK(SBKeep(ops, keepAlive, fovSlider, error));
    ops->sendMsg(ops->ctx, fovSlider, "setMinimumTrackTintColor:", 1, cyanCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovSlider, "setContinuous:", 1, 1, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, fovSlider, "setValue:forKey:", 2,
                          SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, 50.0, error),
                          SBMakeStr(ops, strCls, 0, "minimumValue", error), 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovSlider, "setValue:forKey:", 2,
                          SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, 115.0, error),
                          SBMakeStr(ops, strCls, 0, "maximumValue", error), 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovSlider, "setValue:forKey:", 2,
                          SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, initialSettings.wideCamFOV, error),
                          SBMakeStr(ops, strCls, 0, "value", error), 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, fovSlider, cfNumberCreateFn, keepAlive, numCache, (menuW - 32.0) * 0.5, 37.0, menuW - 56.0, 20.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, fovSlider, 0, 0, 0, NULL, error));

    // 9. Bottom Inset Segmented Bar: Screen Orientation
    uint64_t segTrack = 0;
    if (ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &segTrack, error) && segTrack) {
        ops->sendMsg(ops->ctx, segTrack, "setBackgroundColor:", 1, segTrackBg, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, segTrack, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, segTrack, cfNumberCreateFn, keepAlive, numCache, menuW * 0.5, 365.0, menuW - 32.0, 28.0, error);
        SBSetViewCornerAndBorder(ops, segTrack, cfNumberCreateFn, keepAlive, numCache, 10.0, 0.7, pillBorderCGCol, error);
        ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, segTrack, 0, 0, 0, NULL, error);
    }

    static const char *kOriTitles[3] = {"Tự Động", "Ngang Trái", "Ngang Phải"};
    for (int i = 0; i < 3; ++i) {
        uint64_t b = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "new", 0, 0, 0, 0, 0, &b, error) && b);
        SB_CHECK(SBKeep(ops, keepAlive, b, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setBackgroundColor:", 1, (i == 0) ? activeBg : presetBg, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitle:forState:", 2, SBMakeStr(ops, strCls, 0, kOriTitles[i], error), 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitleColor:forState:", 2, whiteCol, 0, 0, 0, NULL, error));
        if (fontTiny && setFontSel) {
            uint64_t hasSetFont = 0;
            if (ops->sendMsg(ops->ctx, b, "respondsToSelector:", 1, setFontSel, 0, 0, 0, &hasSetFont, error) && (hasSetFont & 0xff)) {
                ops->sendMsg(ops->ctx, b, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
            }
        }
        SB_CHECK(SBSetLayerBoundsAndPos(ops, b, cfNumberCreateFn, keepAlive, numCache, 77.0 + i * 111.0, 365.0, 105.0, 22.0, error));
        SB_CHECK(SBSetViewCornerAndBorder(ops, b, cfNumberCreateFn, keepAlive, numCache, 8.5, 0.0, 0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "addTarget:action:forControlEvents:", 3,
                              eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, b, 0, 0, 0, NULL, error));
        gSB.oriBtnVA[i] = b;
        uint64_t oriCol = (i == 0) ? activeBg : presetBg;
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOriColBase + (uint64_t)i * 8, &oriCol, 8));
    }

    SB_LOG(@"[SB] 4/5 Đã dựng Menu kéo thả trên SpringBoard");
    if (ops->phasePause) SB_CHECK(ops->phasePause(ops->ctx, @"astra-phase-3", error));

    // 10. Initialize shared control slots cleanly (overlayWin stays attached & touch-passthrough with transparent 1x1 PNG)
    SB_PROG(0.92f, @"Đang gắn đồng bộ dữ liệu ESP & kéo thả 60Hz...");
    uint8_t bTrue = 1, bFalse = 0;
    uint64_t initBufLen = gSB.blankPngLen;
    const char *initStatusCStr = "Chờ mở Free Fire VN...";
    double initIconX = 44.0, initIconY = 120.0;
    double initMenuX = portW * 0.5, initMenuY = portH * 0.5;
    double initRot = 0.0;
    double initWinW = menuW, initWinH = menuH;
    double initCardX = menuW * 0.5, initCardY = menuH * 0.5;
    gSB.iconPos = CGPointMake(initIconX, initIconY);
    gSB.menuPos = CGPointMake(initMenuX, initMenuY);
    gSB.lastAppliedRot = 0.0;
    gSB.lastEffOri = 1;

    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufLen, &initBufLen, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &bTrue, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconHidden, &bFalse, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &bFalse, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &bTrue, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconTargetX, &initIconX, sizeof(double)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconTargetY, &initIconY, sizeof(double)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuTargetX, &initMenuX, sizeof(double)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuTargetY, &initMenuY, sizeof(double)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlWinRotRad, &initRot, sizeof(double)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuWinW, &initWinW, sizeof(double)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuWinH, &initWinH, sizeof(double)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuCardX, &initCardX, sizeof(double)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuCardY, &initCardY, sizeof(double)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlStatusCStr, initStatusCStr, strlen(initStatusCStr) + 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFovCStr, fovInitBuf, strlen(fovInitBuf) + 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlAimFovCStr, aimFovInitBuf, strlen(aimFovInitBuf) + 1));
    float initSliderFov = initialSettings.wideCamFOV;
    float initAimFov = initialSettings.aimFovRadius;
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlSliderFOV, &initSliderFov, sizeof(float)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlAimFovSlider, &initAimFov, sizeof(float)));

    // 11. Lean 20Hz tickOps array
    uint64_t invData = SBCreateInv(ops, invCls, dataCls, "dataWithBytesNoCopy:length:freeWhenDone:", keepAlive, error);
    SB_CHECK(invData);
    uint64_t bNoBox = SBBumpAlloc(8);
    uint64_t bNoVal = 0;
    SB_CHECK(bNoBox && FFProcMemWriteForTarget(&gSB.target, bNoBox, &bNoVal, sizeof(bNoVal)));
    SB_CHECK(ops->sendMsg(ops->ctx, invData, "setArgument:atIndex:", 2, bNoBox, 4, 0, 0, NULL, error));

    uint64_t invDataBindPtr = SBCreateInv(ops, invCls, invData, "setArgument:atIndex:", keepAlive, error);
    uint64_t invDataBindLen = SBCreateInv(ops, invCls, invData, "setArgument:atIndex:", keepAlive, error);
    uint64_t invDataRet     = SBCreateInv(ops, invCls, invData, "getReturnValue:", keepAlive, error);
    uint64_t bufPtrSlotBox = SBBumpAlloc(8), bufLenSlotBox = SBBumpAlloc(8);
    uint64_t idx2Box = SBBumpAlloc(8), idx3Box = SBBumpAlloc(8);
    uint64_t scrDataBox = SBBumpAlloc(8);
    SB_CHECK(invDataBindPtr && invDataBindLen && invDataRet &&
             bufPtrSlotBox && bufLenSlotBox && idx2Box && idx3Box && scrDataBox);

    uint64_t bufPtrSlot = gSB.ctrlVA + kSBCtrlActiveBufPtr;
    uint64_t bufLenSlot = gSB.ctrlVA + kSBCtrlActiveBufLen;
    uint64_t idx2 = 2, idx3 = 3;
    uint64_t scrDataSlot = gSB.ctrlVA + kSBCtrlScratchDataPtr;
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, bufPtrSlotBox, &bufPtrSlot, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, bufLenSlotBox, &bufLenSlot, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, idx2Box, &idx2, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, idx3Box, &idx3, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, scrDataBox, &scrDataSlot, 8));

    SB_CHECK(ops->sendMsg(ops->ctx, invDataBindPtr, "setArgument:atIndex:", 2, bufPtrSlotBox, 2, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, invDataBindPtr, "setArgument:atIndex:", 2, idx2Box, 3, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, invDataBindLen, "setArgument:atIndex:", 2, bufLenSlotBox, 2, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, invDataBindLen, "setArgument:atIndex:", 2, idx3Box, 3, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, invDataRet, "setArgument:atIndex:", 2, scrDataBox, 2, 0, 0, NULL, error));

    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invDataBindPtr, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invDataBindLen, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invData, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invDataRet, 0, 0, 0, NULL, error));

    uint64_t invImg = SBCreateInv(ops, invCls, imgCls, "imageWithData:", keepAlive, error);
    uint64_t invImgBind = SBCreateInv(ops, invCls, invImg, "setArgument:atIndex:", keepAlive, error);
    uint64_t invImgRet = SBCreateInv(ops, invCls, invImg, "getReturnValue:", keepAlive, error);
    uint64_t scrImgBox = SBBumpAlloc(8);
    SB_CHECK(invImg && invImgBind && invImgRet && scrImgBox);
    uint64_t scrImgSlot = gSB.ctrlVA + kSBCtrlScratchImgPtr;
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, scrImgBox, &scrImgSlot, 8));
    SB_CHECK(ops->sendMsg(ops->ctx, invImgBind, "setArgument:atIndex:", 2, scrDataBox, 2, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, invImgBind, "setArgument:atIndex:", 2, idx2Box, 3, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, invImgRet, "setArgument:atIndex:", 2, scrImgBox, 2, 0, 0, NULL, error));

    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invImgBind, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invImg, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invImgRet, 0, 0, 0, NULL, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, overlayIV, "setImage:", gSB.ctrlVA + kSBCtrlScratchImgPtr, 2, error));

    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, menuWin, "setHidden:", gSB.ctrlVA + kSBCtrlMenuHidden, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, iconWin, "setHidden:", gSB.ctrlVA + kSBCtrlIconHidden, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, overlayWin, "setHidden:", gSB.ctrlVA + kSBCtrlOverlayHidden, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, testBanner, "setHidden:", gSB.ctrlVA + kSBCtrlTestHidden, 2, error));

    uint64_t iconLayer = 0, iconCardLayer = 0, menuLayer = 0, menuCardLayer = 0, testLayer = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "layer", 0, 0, 0, 0, 0, &iconLayer, error) && iconLayer);
    SB_CHECK(ops->sendMsg(ops->ctx, iconCard, "layer", 0, 0, 0, 0, 0, &iconCardLayer, error) && iconCardLayer);
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "layer", 0, 0, 0, 0, 0, &menuLayer, error) && menuLayer);
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "layer", 0, 0, 0, 0, 0, &menuCardLayer, error) && menuCardLayer);
    SB_CHECK(ops->sendMsg(ops->ctx, testBanner, "layer", 0, 0, 0, 0, 0, &testLayer, error) && testLayer);
    SB_CHECK(SBKeep(ops, keepAlive, iconLayer, error));
    SB_CHECK(SBKeep(ops, keepAlive, iconCardLayer, error));
    SB_CHECK(SBKeep(ops, keepAlive, menuLayer, error));
    SB_CHECK(SBKeep(ops, keepAlive, menuCardLayer, error));
    SB_CHECK(SBKeep(ops, keepAlive, testLayer, error));

    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, iconLayer, gSB.kPX, gSB.ctrlVA + kSBCtrlIconTargetX, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, iconLayer, gSB.kPY, gSB.ctrlVA + kSBCtrlIconTargetY, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, iconCardLayer, gSB.kRotZ, gSB.ctrlVA + kSBCtrlWinRotRad, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, menuLayer, gSB.kPX, gSB.ctrlVA + kSBCtrlMenuTargetX, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, menuLayer, gSB.kPY, gSB.ctrlVA + kSBCtrlMenuTargetY, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, menuLayer, gSB.kBW, gSB.ctrlVA + kSBCtrlMenuWinW, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, menuLayer, gSB.kBH, gSB.ctrlVA + kSBCtrlMenuWinH, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, menuCardLayer, gSB.kPX, gSB.ctrlVA + kSBCtrlMenuCardX, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, menuCardLayer, gSB.kPY, gSB.ctrlVA + kSBCtrlMenuCardY, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, menuCardLayer, gSB.kRotZ, gSB.ctrlVA + kSBCtrlWinRotRad, gSB.ctrlVA + kSBCtrlScratchNum, error));
    SB_CHECK(SBAppendDoubleLayerKeyPathUpdater(ops, invCls, numCls, tickOps, keepAlive, testLayer, gSB.kRotZ, gSB.ctrlVA + kSBCtrlWinRotRad, gSB.ctrlVA + kSBCtrlScratchNum, error));

    // Live SpringBoard RAM readback getters for overlayWin & overlayIV
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, overlayWin, "isHidden", gSB.ctrlVA + kSBCtrlReadOvHidden, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, overlayWin, "windowLevel", gSB.ctrlVA + kSBCtrlReadOvLevel, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, overlayWin, "alpha", gSB.ctrlVA + kSBCtrlReadOvAlpha, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, overlayWin, "frame", gSB.ctrlVA + kSBCtrlReadOvFrame, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, overlayIV, "image", gSB.ctrlVA + kSBCtrlReadOvIVImg, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, overlayIV, "isHidden", gSB.ctrlVA + kSBCtrlReadOvIVHidden, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, overlayIV, "frame", gSB.ctrlVA + kSBCtrlReadOvIVFrame, error));

    SB_CHECK(SBAppendPanReader(ops, invCls, tickOps, keepAlive, panIcon, overlayWin, gSB.ctrlVA + kSBCtrlIconPanState, gSB.ctrlVA + kSBCtrlIconPanPt, error));
    SB_CHECK(SBAppendPanReader(ops, invCls, tickOps, keepAlive, panMenu, overlayWin, gSB.ctrlVA + kSBCtrlMenuPanState, gSB.ctrlVA + kSBCtrlMenuPanPt, error));

    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, eventQueue, "count", gSB.ctrlVA + kSBCtrlEventCount, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, eventQueue, "lastObject", gSB.ctrlVA + kSBCtrlLastEventBtn, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, fovSlider, "value", gSB.ctrlVA + kSBCtrlSliderFOV, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, aimFovSlider, "value", gSB.ctrlVA + kSBCtrlAimFovSlider, error));
    uint64_t actOriSel = ops->sel(ops->ctx, "activeInterfaceOrientation");
    uint64_t canActOri = 0;
    if (actOriSel && ops->sendMsg(ops->ctx, app, "respondsToSelector:", 1, actOriSel, 0, 0, 0, &canActOri, error) && (canActOri & 0xff)) {
        SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, app, "activeInterfaceOrientation", gSB.ctrlVA + kSBCtrlDeviceOri, error));
    } else {
        uint64_t oriSel = ops->sel(ops->ctx, "interfaceOrientation");
        uint64_t canOri = 0;
        if (oriSel && ops->sendMsg(ops->ctx, windowScene, "respondsToSelector:", 1, oriSel, 0, 0, 0, &canOri, error) && (canOri & 0xff)) {
            SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, windowScene, "interfaceOrientation", gSB.ctrlVA + kSBCtrlDeviceOri, error));
        }
    }

    uint64_t invStatMake = SBCreateInv(ops, invCls, strCls, "stringWithUTF8String:", keepAlive, error);
    uint64_t statCStrBox = SBBumpAlloc(8), statPtrVal = gSB.ctrlVA + kSBCtrlStatusCStr;
    SB_CHECK(invStatMake && statCStrBox && FFProcMemWriteForTarget(&gSB.target, statCStrBox, &statPtrVal, 8));
    SB_CHECK(ops->sendMsg(ops->ctx, invStatMake, "setArgument:atIndex:", 2, statCStrBox, 2, 0, 0, NULL, error));
    uint64_t invStatRet = SBCreateInv(ops, invCls, invStatMake, "getReturnValue:", keepAlive, error);
    uint64_t scrStatBox = SBBumpAlloc(8), scrStatSlot = gSB.ctrlVA + kSBCtrlScratchStatStr;
    SB_CHECK(invStatRet && scrStatBox && FFProcMemWriteForTarget(&gSB.target, scrStatBox, &scrStatSlot, 8));
    SB_CHECK(ops->sendMsg(ops->ctx, invStatRet, "setArgument:atIndex:", 2, scrStatBox, 2, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invStatMake, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invStatRet, 0, 0, 0, NULL, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, statusLbl, "setText:", gSB.ctrlVA + kSBCtrlScratchStatStr, 2, error));

    uint64_t invFovMake = SBCreateInv(ops, invCls, strCls, "stringWithUTF8String:", keepAlive, error);
    uint64_t fovCStrBox = SBBumpAlloc(8), fovPtrVal = gSB.ctrlVA + kSBCtrlFovCStr;
    SB_CHECK(invFovMake && fovCStrBox && FFProcMemWriteForTarget(&gSB.target, fovCStrBox, &fovPtrVal, 8));
    SB_CHECK(ops->sendMsg(ops->ctx, invFovMake, "setArgument:atIndex:", 2, fovCStrBox, 2, 0, 0, NULL, error));
    uint64_t invFovRet = SBCreateInv(ops, invCls, invFovMake, "getReturnValue:", keepAlive, error);
    uint64_t scrFovBox = SBBumpAlloc(8), scrFovSlot = gSB.ctrlVA + kSBCtrlScratchFovStr;
    SB_CHECK(invFovRet && scrFovBox && FFProcMemWriteForTarget(&gSB.target, scrFovBox, &scrFovSlot, 8));
    SB_CHECK(ops->sendMsg(ops->ctx, invFovRet, "setArgument:atIndex:", 2, scrFovBox, 2, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invFovMake, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invFovRet, 0, 0, 0, NULL, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, fovValLbl, "setText:", gSB.ctrlVA + kSBCtrlScratchFovStr, 2, error));

    uint64_t invAimFovMake = SBCreateInv(ops, invCls, strCls, "stringWithUTF8String:", keepAlive, error);
    uint64_t aimFovCStrBox = SBBumpAlloc(8), aimFovPtrVal = gSB.ctrlVA + kSBCtrlAimFovCStr;
    SB_CHECK(invAimFovMake && aimFovCStrBox && FFProcMemWriteForTarget(&gSB.target, aimFovCStrBox, &aimFovPtrVal, 8));
    SB_CHECK(ops->sendMsg(ops->ctx, invAimFovMake, "setArgument:atIndex:", 2, aimFovCStrBox, 2, 0, 0, NULL, error));
    uint64_t invAimFovRet = SBCreateInv(ops, invCls, invAimFovMake, "getReturnValue:", keepAlive, error);
    uint64_t scrAimFovBox = SBBumpAlloc(8), scrAimFovSlot = gSB.ctrlVA + kSBCtrlScratchAimFovStr;
    SB_CHECK(invAimFovRet && scrAimFovBox && FFProcMemWriteForTarget(&gSB.target, scrAimFovBox, &scrAimFovSlot, 8));
    SB_CHECK(ops->sendMsg(ops->ctx, invAimFovRet, "setArgument:atIndex:", 2, scrAimFovBox, 2, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invAimFovMake, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invAimFovRet, 0, 0, 0, NULL, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, aimFovValLbl, "setText:", gSB.ctrlVA + kSBCtrlScratchAimFovStr, 2, error));

    for (int i = 0; i < 8; ++i) {
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[i], "setText:",
                                       gSB.ctrlVA + kSBCtrlBadgeStrBase + (uint64_t)i * 8, 2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[i], "setTextColor:",
                                       gSB.ctrlVA + kSBCtrlBadgeColorBase + (uint64_t)i * 8, 2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.toggleBtnVA[i], "setBackgroundColor:",
                                       gSB.ctrlVA + kSBCtrlTileBgBase + (uint64_t)i * 8, 2, error));
    }
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[8], "setText:", gSB.ctrlVA + kSBCtrlCamBadgeStr, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[8], "setTextColor:", gSB.ctrlVA + kSBCtrlCamBadgeCol, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.toggleBtnVA[8], "setBackgroundColor:", gSB.ctrlVA + kSBCtrlTileBgBase + 8 * 8, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[9], "setText:", gSB.ctrlVA + kSBCtrlAimBadgeStr, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[9], "setTextColor:", gSB.ctrlVA + kSBCtrlAimBadgeCol, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.toggleBtnVA[9], "setBackgroundColor:", gSB.ctrlVA + kSBCtrlTileBgBase + 9 * 8, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[10], "setText:", gSB.ctrlVA + kSBCtrlFovCircBadgeStr, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[10], "setTextColor:", gSB.ctrlVA + kSBCtrlFovCircBadgeCol, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.toggleBtnVA[10], "setBackgroundColor:", gSB.ctrlVA + kSBCtrlTileBgBase + 10 * 8, 2, error));
    for (int i = 0; i < 3; ++i) {
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.boneBtnVA[i], "setBackgroundColor:",
                                       gSB.ctrlVA + kSBCtrlBoneColBase + (uint64_t)i * 8, 2, error));
    }
    for (int i = 0; i < 4; ++i) {
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.modeBtnVA[i], "setBackgroundColor:",
                                       gSB.ctrlVA + kSBCtrlModeColBase + (uint64_t)i * 8, 2, error));
    }
    for (int i = 0; i < 3; ++i) {
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, gSB.oriBtnVA[i], "setBackgroundColor:",
                                       gSB.ctrlVA + kSBCtrlOriColBase + (uint64_t)i * 8, 2, error));
    }

    if (ops->phasePause) SB_CHECK(ops->phasePause(ops->ctx, @"astra-phase-4", error));

    // 12. Master invocation driving `tickOps` every 50ms (20Hz)
    uint64_t tickInvokeSel = ops->sel(ops->ctx, "invoke");
    uint64_t masterInv = SBCreateInv(ops, invCls, tickOps, "makeObjectsPerformSelector:", keepAlive, error);
    uint64_t selBoxVA = SBBumpAlloc(8);
    SB_CHECK(tickInvokeSel && masterInv && selBoxVA);
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, selBoxVA, &tickInvokeSel, sizeof(tickInvokeSel)));
    SB_CHECK(ops->sendMsg(ops->ctx, masterInv, "setArgument:atIndex:", 2, selBoxVA, 2, 0, 0, NULL, error));

    // Dry-run tickOps ONCE synchronously while all windows are still hidden to catch any fault cleanly!
    SB_PROG(0.96f, @"Đang chạy kiểm tra an toàn tickOps trên SpringBoard...");
    SB_CHECK(ops->sendMsg(ops->ctx, masterInv, "invoke", 0, 0, 0, 0, 0, NULL, error));

    SB_CHECK(atofFn != 0);
    char timerRateBuf[16] = "0.016";
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTempCStr, timerRateBuf, sizeof("0.016")));
    uint64_t rateArg = gSB.ctrlVA + kSBCtrlTempCStr;
    SB_CHECK(ops->callFn(ops->ctx, atofFn, 1, &rateArg, NULL, error));

    uint64_t timerObj = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, timerCls, "scheduledTimerWithTimeInterval:invocation:repeats:",
                          2, masterInv, 1, 0, 0, &timerObj, error) && timerObj);
    SB_CHECK(SBKeep(ops, keepAlive, timerObj, error));
    if (cfRunLoopGetMainFn && cfRunLoopAddTimerFn && rlCommonModes) {
        uint64_t mainRL = 0;
        if (ops->callFn(ops->ctx, cfRunLoopGetMainFn, 0, NULL, &mainRL, error) && mainRL) {
            uint64_t addArgs[3] = {mainRL, timerObj, rlCommonModes};
            ops->callFn(ops->ctx, cfRunLoopAddTimerFn, 3, addArgs, NULL, error);
        }
    }

    // 13. Attach overlayWin (transparent 1x1 PNG, touch-passthrough) & floating icon immediately
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setHidden:", 1, 0, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "setHidden:", 1, 0, 0, 0, 0, NULL, error));
    SB_PROG(1.00f, @"Hoàn tất! Đang hiển thị Icon nổi kéo thả.");
    SB_LOG(@"[SB] 5/5 Hoàn tất! Đang hiển thị Icon nổi trên SpringBoard.");
    return YES;
}

#pragma mark - Public Bridge API

BOOL SBOverlayStart(FFHUDSettings *ioSettings,
                    void (^progress)(float pct, NSString *stage),
                    void (^logger)(NSString *line),
                    NSString **outError) {
    if (!ioSettings) {
        if (outError) *outError = @"Invalid settings pointer";
        return NO;
    }

    if (progress) progress(0.32f, @"Đang đọc kích thước màn hình...");
    __block CGSize screenSz = CGSizeZero;
    void (^mainWork)(void) = ^{
        SBResolveScreenBounds(&screenSz);
    };
    if ([NSThread isMainThread]) {
        mainWork();
    } else {
        dispatch_sync(dispatch_get_main_queue(), mainWork);
    }

    memset(&gSB, 0, sizeof(gSB));
    gSBLastStatusStr = nil;

    CGFloat w = fmin(screenSz.width, screenSz.height);
    CGFloat h = fmax(screenSz.width, screenSz.height);
    if (w < 300.0 || h < 500.0) {
        w = 390.0;
        h = 844.0;
    }
    gSB.portraitBounds = CGSizeMake(w, h);
    gSB.orientationMode = SBOrientationAuto;
    gSB.lastObservedSliderFOV = ioSettings->wideCamFOV;
    gSB.lastDisplayedFOV = ioSettings->wideCamFOV;
    gSB.lastSyncedSettings = *ioSettings;
    gSB.hasSyncedSettings = YES;

    if (progress) progress(0.36f, @"Đang gắn vào pmap của SpringBoard...");
    NSString *attachErr = nil;
    if (!FFProcMemAttachHandle(@[@"SpringBoard"], &gSB.target, &attachErr)) {
        if (outError) *outError = attachErr ?: @"Không attach được pmap của SpringBoard";
        return NO;
    }

    if (progress) progress(0.40f, @"Đang mở phiên RemoteCall với SpringBoard...");
    if (logger) {
        logger(@"[SB] 0/5 Đang mở phiên RemoteCall an toàn tới SpringBoard...");
        usleep(35000);
    }

    FFHUDSettings snapshotSettings = *ioSettings;
    NSError *rcErr = nil;
    BOOL ok = NO;
    RCDemoTarget targetMode = RCDemoCurrentTarget();

    if (targetMode == RCDemoTargetDuo) {
        if (!krw_duo_remotecall_milestone_is_supported()) {
            if (outError) *outError = @"Duo RemoteCall không hỗ trợ trên cấu hình kernel hiện tại";
            return NO;
        }
        static dispatch_once_t duoWorkerOnce;
        dispatch_once(&duoWorkerOnce, ^{
            RCDuoWorkerIOPrepareLocalToken();
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                RCDuoWorkerIOServer();
            });
        });
        RCDuoWorkerIO workerIO = {.fd = -1};
        NSError *wErr = nil;
        if (!RCDuoWorkerIOConnect(&workerIO, NULL, &wErr) ||
            !krw_duo_attach_worker_io(&workerIO, &wErr)) {
            RCDuoWorkerIOClose(&workerIO);
            if (outError) *outError = wErr.localizedDescription ?: @"Không kết nối được Duo worker";
            return NO;
        }
        ok = krw_duo_run_custom_session(^BOOL(const RCSpringBoardSessionOps *ops, NSError **blkErr) {
            return SBRunSetupInSpringBoard(ops, snapshotSettings, progress, logger, blkErr);
        }, logger, &rcErr);
        krw_duo_detach_worker_io();
        RCDuoWorkerIOClose(&workerIO);
    } else if (targetMode == RCDemoTargetLegacy) {
        if (!rc_compat_init()) {
            if (outError) *outError = @"Legacy layout compatibility init failed (rc_compat_init)";
            return NO;
        }
        const BOOL useSocket = krw_uses_socket_carrier();
        NSString *bulkErr = nil;
        if (!useSocket) {
            if (!RCBulkSessionAdmit(&bulkErr) || !RCBulkSessionBegin(&bulkErr)) {
                if (outError) *outError = bulkErr ?: @"RCBulkSession unavailable for Legacy RemoteCall";
                return NO;
            }
        }
        int rc = rc_run_custom_session(^BOOL(const RCSpringBoardSessionOps *ops, NSError **blkErr) {
            return SBRunSetupInSpringBoard(ops, snapshotSettings, progress, logger, blkErr);
        }, logger, &rcErr);
        if (!useSocket) {
            RCBulkSessionEnd(NULL);
        }
        ok = (rc == 0);
    } else {
        if (outError) *outError = @"Target kernel không hỗ trợ RemoteCall";
        return NO;
    }

    if (!ok || !gSB.ctrlVA || !gSB.frameBytesVA[0] || !gSB.frameBytesVA[1]) {
        if (outError) *outError = rcErr.localizedDescription ?: @"SpringBoard RemoteCall session aborted";
        memset(&gSB, 0, sizeof(gSB));
        return NO;
    }

    gSB.started = YES;
    gSB.active = YES;
    return YES;
}

void SBOverlaySetActive(BOOL active) {
    if (!gSB.started || !gSB.ctrlVA) return;
    gSB.active = active;
    uint8_t iconHide = active ? 0 : 1;
    uint8_t menuHide = active ? (gSB.menuOpen ? 0 : 1) : 1;
    uint8_t ovHide = active ? 0 : 1;
    uint8_t testHide = (active && gSB.testOverlayEnabled) ? 0 : 1;
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconHidden, &iconHide, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &menuHide, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &testHide, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
    if (!active) {
        SBOverlayPushPNGFrame(nil);
    }
}

void SBOverlayPushPNGFrame(NSData *pngData) {
    if (!gSB.started || !gSB.ctrlVA) return;

    if (!pngData || pngData.length == 0 || pngData.length > kSBFrameCapacity || !gSB.active) {
        int slot = gSB.writeSlot & 1;
        uint64_t dstVA = gSB.frameBytesVA[slot];
        if (gSB.active && dstVA && gSB.blankPngLen > 0 &&
            FFProcMemWriteForTarget(&gSB.target, dstVA, gSB.blankPngBytes, gSB.blankPngLen)) {
            struct {
                uint64_t ptr;
                uint64_t len;
            } bufMeta = {dstVA, (uint64_t)gSB.blankPngLen};
            uint8_t ovHide = 0;
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufPtr, &bufMeta, sizeof(bufMeta));
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
            gSB.writeSlot = slot ^ 1;
            return;
        }
        uint8_t ovHide = gSB.testOverlayEnabled && gSB.active ? 0 : 1;
        uint64_t zeroLen = 0;
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufLen, &zeroLen, 8);
        return;
    }

    int slot = gSB.writeSlot & 1;
    uint64_t dstVA = gSB.frameBytesVA[slot];
    if (!dstVA) return;

    BOOL wrote = FFProcMemWriteForTarget(&gSB.target, dstVA, pngData.bytes, pngData.length);
    if (!wrote) {
        // Retry alternate slot in case one buffer's pages were evicted
        slot ^= 1;
        dstVA = gSB.frameBytesVA[slot];
        wrote = dstVA && FFProcMemWriteForTarget(&gSB.target, dstVA, pngData.bytes, pngData.length);
    }
    if (wrote) {
        struct {
            uint64_t ptr;
            uint64_t len;
        } bufMeta = {dstVA, (uint64_t)pngData.length};
        uint8_t ovHide = 0;
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufPtr, &bufMeta, sizeof(bufMeta));
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
        gSB.writeSlot = slot ^ 1;
    }
}

static NSInteger SBResolveEffectiveOrientation(SBOrientationMode mode, int64_t uiOri, BOOL gameAttached) {
    static NSInteger sLastKnownLandOri = 3; // Default Landscape (notch left) for Free Fire
    if (mode == SBOrientationLandscapeLeft) return 3;
    if (mode == SBOrientationLandscapeRight) return 4;
    if (mode == SBOrientationPortrait) return 1;
    if (uiOri == 3 || uiOri == 4) {
        sLastKnownLandOri = (NSInteger)uiOri;
        return (NSInteger)uiOri;
    }
    if (gameAttached) {
        return sLastKnownLandOri;
    }
    return 1;
}

static void SBSyncAllBadges(const FFHUDSettings *s) {
    if (!s || !gSB.ctrlVA) return;
    BOOL vals[11] = {
        s->espEnabled, s->showBots, s->showLine, s->showBox,
        s->showHP, s->showName, s->showDistance, s->showSkeleton,
        s->wideCamEnabled, s->aimEnabled, s->showAimFov,
    };
    uint64_t strs[8], cols[8], bgs[11];
    for (int i = 0; i < 8; ++i) {
        strs[i] = vals[i] ? gSB.onStrVA : gSB.offStrVA;
        cols[i] = vals[i] ? gSB.greenColorVA : gSB.mutedColorVA;
        bgs[i]  = vals[i] ? gSB.tileOnBgVA : gSB.tileOffBgVA;
    }
    uint64_t camStr = vals[8] ? gSB.onStrVA : gSB.offStrVA;
    uint64_t camCol = vals[8] ? gSB.greenColorVA : gSB.mutedColorVA;
    uint64_t aimStr = vals[9] ? gSB.onStrVA : gSB.offStrVA;
    uint64_t aimCol = vals[9] ? gSB.greenColorVA : gSB.mutedColorVA;
    uint64_t fcStr  = vals[10] ? gSB.onStrVA : gSB.offStrVA;
    uint64_t fcCol  = vals[10] ? gSB.greenColorVA : gSB.mutedColorVA;
    for (int i = 8; i < 11; ++i) bgs[i] = vals[i] ? gSB.tileOnBgVA : gSB.tileOffBgVA;
    uint64_t boneCols[3], modeCols[4];
    for (int i = 0; i < 3; ++i) boneCols[i] = (s->aimBone == i) ? gSB.oriActiveColorVA : gSB.oriIdleColorVA;
    for (int i = 0; i < 4; ++i) modeCols[i] = (s->aimTrigger == i) ? gSB.oriActiveColorVA : gSB.oriIdleColorVA;

    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeStrBase, strs, sizeof(strs));
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeColorBase, cols, sizeof(cols));
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlCamBadgeStr, &camStr, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlCamBadgeCol, &camCol, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlAimBadgeStr, &aimStr, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlAimBadgeCol, &aimCol, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFovCircBadgeStr, &fcStr, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFovCircBadgeCol, &fcCol, 8);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTileBgBase, bgs, sizeof(bgs));
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBoneColBase, boneCols, sizeof(boneCols));
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlModeColBase, modeCols, sizeof(modeCols));
}

static void SBSyncOriButtons(SBOrientationMode mode) {
    if (!gSB.ctrlVA) return;
    uint64_t cols[3];
    for (int i = 0; i < 3; ++i) {
        cols[i] = ((NSInteger)mode == i) ? gSB.oriActiveColorVA : gSB.oriIdleColorVA;
    }
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOriColBase, cols, sizeof(cols));
}

BOOL SBOverlayIsInteracting(void) {
    return gSB.started && (gSB.draggingIcon || gSB.draggingMenu || gSB.menuOpen);
}

void SBOverlayPollAndSync(FFHUDSettings *ioSettings,
                          BOOL gameAttached,
                          BOOL inMatch,
                          int32_t enemyCount,
                          NSString *statusSummary,
                          SBLiveHUDState *outState) {
    if (!gSB.started || !gSB.ctrlVA || !ioSettings) {
        if (outState) {
            memset(outState, 0, sizeof(*outState));
            outState->portraitBounds = gSB.portraitBounds.width > 0 ? gSB.portraitBounds : CGSizeMake(390, 844);
            outState->logicalScreenSize = outState->portraitBounds;
            outState->effectiveOrientation = 1;
        }
        return;
    }

    BOOL settingsChanged = NO;
    BOOL sliderChanged = NO;

    uint8_t stateBlock[0x110] = {0};
    if (!FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlEventCount, stateBlock, sizeof(stateBlock))) {
        return;
    }
    uint64_t evCount = 0, lastBtn = 0;
    float sliderFOV = ioSettings->wideCamFOV;
    int64_t devOri = 0, iconPanState = 0, menuPanState = 0;
    double iconPanXY[2] = {0}, menuPanXY[2] = {0};
    memcpy(&evCount,      stateBlock + (kSBCtrlEventCount   - kSBCtrlEventCount), sizeof(evCount));
    memcpy(&lastBtn,      stateBlock + (kSBCtrlLastEventBtn - kSBCtrlEventCount), sizeof(lastBtn));
    memcpy(&sliderFOV,    stateBlock + (kSBCtrlSliderFOV    - kSBCtrlEventCount), sizeof(sliderFOV));
    memcpy(&devOri,       stateBlock + (kSBCtrlDeviceOri    - kSBCtrlEventCount), sizeof(devOri));
    memcpy(&iconPanState, stateBlock + (kSBCtrlIconPanState - kSBCtrlEventCount), sizeof(iconPanState));
    memcpy(iconPanXY,     stateBlock + (kSBCtrlIconPanPt    - kSBCtrlEventCount), sizeof(iconPanXY));
    memcpy(&menuPanState, stateBlock + (kSBCtrlMenuPanState - kSBCtrlEventCount), sizeof(menuPanState));
    memcpy(menuPanXY,     stateBlock + (kSBCtrlMenuPanPt    - kSBCtrlEventCount), sizeof(menuPanXY));

    if (isfinite(sliderFOV) && sliderFOV >= 50.0f && sliderFOV <= 115.0f &&
        fabsf(sliderFOV - gSB.lastObservedSliderFOV) >= 0.4f) {
        gSB.lastObservedSliderFOV = sliderFOV;
        if (fabsf(ioSettings->wideCamFOV - sliderFOV) >= 0.4f) {
            ioSettings->wideCamFOV = sliderFOV;
            sliderChanged = YES;
        }
    }

    float aimFovVal = FFProcReadF32ForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlAimFovSlider);
    if (isfinite(aimFovVal) && aimFovVal >= 40.0f && aimFovVal <= 260.0f &&
        fabsf(aimFovVal - gSB.lastObservedAimFov) >= 0.8f) {
        gSB.lastObservedAimFov = aimFovVal;
        if (fabsf(ioSettings->aimFovRadius - aimFovVal) >= 0.8f) {
            ioSettings->aimFovRadius = aimFovVal;
            settingsChanged = YES;
        }
    }

    if (evCount > gSB.lastHandledEventCount && lastBtn != 0) {
        gSB.lastHandledEventCount = evCount;
        if (lastBtn == gSB.iconTapVA) {
            gSB.menuOpen = !gSB.menuOpen;
            uint8_t mHide = gSB.menuOpen ? 0 : 1;
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &mHide, 1);
        } else if (lastBtn == gSB.closeBtnVA) {
            gSB.menuOpen = NO;
            uint8_t mHide = 1;
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &mHide, 1);
        } else {
            for (int i = 0; i < 11; ++i) {
                if (lastBtn == gSB.toggleBtnVA[i]) {
                    switch (i) {
                        case 0:  ioSettings->espEnabled     = !ioSettings->espEnabled; break;
                        case 1:  ioSettings->showBots       = !ioSettings->showBots; break;
                        case 2:  ioSettings->showLine       = !ioSettings->showLine; break;
                        case 3:  ioSettings->showBox        = !ioSettings->showBox; break;
                        case 4:  ioSettings->showHP         = !ioSettings->showHP; break;
                        case 5:  ioSettings->showName       = !ioSettings->showName; break;
                        case 6:  ioSettings->showDistance   = !ioSettings->showDistance; break;
                        case 7:  ioSettings->showSkeleton   = !ioSettings->showSkeleton; break;
                        case 8:  ioSettings->wideCamEnabled = !ioSettings->wideCamEnabled; break;
                        case 9:  ioSettings->aimEnabled     = !ioSettings->aimEnabled; break;
                        case 10: ioSettings->showAimFov     = !ioSettings->showAimFov; break;
                    }
                    settingsChanged = YES;
                    break;
                }
            }
            for (int i = 0; i < 3; ++i) {
                if (lastBtn == gSB.boneBtnVA[i]) {
                    ioSettings->aimBone = i;
                    settingsChanged = YES;
                    break;
                }
            }
            for (int i = 0; i < 4; ++i) {
                if (lastBtn == gSB.modeBtnVA[i]) {
                    ioSettings->aimTrigger = i;
                    settingsChanged = YES;
                    break;
                }
            }
            for (int i = 0; i < 3; ++i) {
                if (lastBtn == gSB.oriBtnVA[i]) {
                    gSB.orientationMode = (SBOrientationMode)i;
                    break;
                }
            }
        }
    }

    CGFloat portW = gSB.portraitBounds.width > 0 ? gSB.portraitBounds.width : 390.0;
    CGFloat portH = gSB.portraitBounds.height > 0 ? gSB.portraitBounds.height : 844.0;

    if ((iconPanState == 1 || iconPanState == 2) &&
        isfinite(iconPanXY[0]) && isfinite(iconPanXY[1])) {
        if (!gSB.draggingIcon) {
            gSB.draggingIcon = YES;
            CGFloat dx = gSB.iconPos.x - iconPanXY[0];
            CGFloat dy = gSB.iconPos.y - iconPanXY[1];
            if (fabs(dx) > 48.0 || fabs(dy) > 48.0) {
                dx = 0.0;
                dy = 0.0;
            }
            gSB.iconDragOffset = CGPointMake(dx, dy);
        }
        double nxy[2] = {
            fmax(28.0, fmin(portW - 28.0, iconPanXY[0] + gSB.iconDragOffset.x)),
            fmax(48.0, fmin(portH - 36.0, iconPanXY[1] + gSB.iconDragOffset.y)),
        };
        if (fabs(nxy[0] - gSB.iconPos.x) > 0.1 || fabs(nxy[1] - gSB.iconPos.y) > 0.1) {
            gSB.iconPos = CGPointMake(nxy[0], nxy[1]);
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconTargetX, nxy, sizeof(nxy));
        }
    } else {
        gSB.draggingIcon = NO;
    }

    if (gSB.menuOpen && (menuPanState == 1 || menuPanState == 2) &&
        isfinite(menuPanXY[0]) && isfinite(menuPanXY[1])) {
        if (!gSB.draggingMenu) {
            gSB.draggingMenu = YES;
            CGFloat dx = gSB.menuPos.x - menuPanXY[0];
            CGFloat dy = gSB.menuPos.y - menuPanXY[1];
            if (fabs(dx) > 220.0 || fabs(dy) > 200.0) {
                dx = 0.0;
                dy = 0.0;
            }
            gSB.menuDragOffset = CGPointMake(dx, dy);
        }
        double nxy[2] = {
            fmax(76.0, fmin(portW - 76.0, menuPanXY[0] + gSB.menuDragOffset.x)),
            fmax(96.0, fmin(portH - 96.0, menuPanXY[1] + gSB.menuDragOffset.y)),
        };
        if (fabs(nxy[0] - gSB.menuPos.x) > 0.1 || fabs(nxy[1] - gSB.menuPos.y) > 0.1) {
            gSB.menuPos = CGPointMake(nxy[0], nxy[1]);
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuTargetX, nxy, sizeof(nxy));
        }
    } else {
        gSB.draggingMenu = NO;
    }

    if (!gSB.hasSyncedOriMode || gSB.lastSyncedOriMode != gSB.orientationMode) {
        gSB.lastSyncedOriMode = gSB.orientationMode;
        gSB.hasSyncedOriMode = YES;
        SBSyncOriButtons(gSB.orientationMode);
    }

    if (!gSB.hasSyncedSettings ||
        memcmp(&gSB.lastSyncedSettings, ioSettings, sizeof(*ioSettings)) != 0) {
        gSB.lastSyncedSettings = *ioSettings;
        gSB.hasSyncedSettings = YES;
        SBSyncAllBadges(ioSettings);
    }

    if (fabsf(ioSettings->wideCamFOV - gSB.lastDisplayedFOV) >= 0.4f) {
        gSB.lastDisplayedFOV = ioSettings->wideCamFOV;
        char fbuf[64];
        snprintf(fbuf, sizeof(fbuf), "FOV: %.0f°", ioSettings->wideCamFOV);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFovCStr, fbuf, strlen(fbuf) + 1);
    }
    if (fabsf(ioSettings->aimFovRadius - gSB.lastDisplayedAimFov) >= 0.8f) {
        gSB.lastDisplayedAimFov = ioSettings->aimFovRadius;
        char abuf[32];
        snprintf(abuf, sizeof(abuf), "%.0f px", ioSettings->aimFovRadius);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlAimFovCStr, abuf, strlen(abuf) + 1);
    }

    NSString *effectiveStatus = statusSummary;
    if (!effectiveStatus) {
        if (inMatch) {
            effectiveStatus = [NSString stringWithFormat:@"Trong trận • %d mục tiêu", (int)enemyCount];
        } else {
            effectiveStatus = @"Đã gắn Free Fire VN • Sảnh chờ";
        }
    }
    if (!gSBLastStatusStr || ![gSBLastStatusStr isEqualToString:effectiveStatus]) {
        gSBLastStatusStr = [effectiveStatus copy];
        char sbuf[128] = {0};
        strlcpy(sbuf, effectiveStatus.UTF8String ?: "", sizeof(sbuf));
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlStatusCStr, sbuf, strlen(sbuf) + 1);
    }

    NSInteger effOri = SBResolveEffectiveOrientation(gSB.orientationMode, devOri, gameAttached);
    double targetRot = (effOri == 3) ? M_PI_2 : ((effOri == 4) ? -M_PI_2 : 0.0);
    if (effOri != gSB.lastEffOri || fabs(targetRot - gSB.lastAppliedRot) > 0.01) {
        gSB.lastEffOri = effOri;
        gSB.lastAppliedRot = targetRot;
        BOOL isLand = (effOri == 3 || effOri == 4);
        double winGeo[4] = {
            isLand ? 384.0 : 376.0,
            isLand ? 376.0 : 384.0,
            isLand ? 192.0 : 188.0,
            isLand ? 188.0 : 192.0,
        };
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlWinRotRad, &targetRot, sizeof(double));
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuWinW, winGeo, sizeof(winGeo));
    }
    CGSize logicalSz = (effOri == 3 || effOri == 4)
        ? CGSizeMake(gSB.portraitBounds.height, gSB.portraitBounds.width)
        : gSB.portraitBounds;

    if (outState) {
        outState->isActive = YES;
        outState->menuOpen = gSB.menuOpen;
        outState->orientationMode = gSB.orientationMode;
        outState->effectiveOrientation = effOri;
        outState->portraitBounds = gSB.portraitBounds;
        outState->logicalScreenSize = logicalSz;
        outState->sliderFOV = ioSettings->wideCamFOV;
        outState->sliderFOVChanged = sliderChanged;
        outState->settingsChanged = settingsChanged;
    }
}

void SBOverlaySetTestOverlay(BOOL enabled) {
    gSB.testOverlayEnabled = enabled;
    if (!gSB.started || !gSB.ctrlVA) return;
    uint8_t testHide = (gSB.active && enabled) ? 0 : 1;
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &testHide, 1);
    if (gSB.active && enabled) {
        uint8_t ovHide = 0;
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
    }
}

NSString *SBOverlayReadbackDiagnostics(void) {
    if (!gSB.started || !gSB.ctrlVA) {
        return @"[SB-READBACK] chưa khởi tạo SpringBoard overlay";
    }
    uint8_t dump[0x1F0] = {0};
    if (!FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA, dump, sizeof(dump))) {
        return [NSString stringWithFormat:@"[SB-READBACK] đọc ctrlVA=%#llx thất bại", gSB.ctrlVA];
    }
    uint64_t bufPtr = 0, bufLen = 0, scrData = 0, scrImg = 0, ovIVImg = 0;
    uint8_t menuHide = 0, iconHide = 0, ovHide = 0, testHide = 0, readOvHide = 0, readIVHide = 0;
    double ovLevel = 0, ovAlpha = 0, ovFrame[4] = {0}, ivFrame[4] = {0};
    memcpy(&bufPtr,     dump + kSBCtrlActiveBufPtr,    8);
    memcpy(&bufLen,     dump + kSBCtrlActiveBufLen,    8);
    memcpy(&scrData,    dump + kSBCtrlScratchDataPtr,  8);
    memcpy(&scrImg,     dump + kSBCtrlScratchImgPtr,   8);
    menuHide   = dump[kSBCtrlMenuHidden];
    iconHide   = dump[kSBCtrlIconHidden];
    ovHide     = dump[kSBCtrlOverlayHidden];
    testHide   = dump[kSBCtrlTestHidden];
    readOvHide = dump[kSBCtrlReadOvHidden];
    readIVHide = dump[kSBCtrlReadOvIVHidden];
    memcpy(&ovLevel,    dump + kSBCtrlReadOvLevel,     8);
    memcpy(&ovAlpha,    dump + kSBCtrlReadOvAlpha,     8);
    memcpy(ovFrame,     dump + kSBCtrlReadOvFrame,     32);
    memcpy(ivFrame,     dump + kSBCtrlReadOvIVFrame,   32);
    memcpy(&ovIVImg,    dump + kSBCtrlReadOvIVImg,     8);

    return [NSString stringWithFormat:
        @"[SB-READBACK] sbPID=%d win=%#llx iv=%#llx testView=%#llx | "
        @"slot(ovHide=%u testHide=%u iconHide=%u menuHide=%u buf=%#llx len=%llu) | "
        @"tickOps(scrData=%#llx scrImg=%#llx ovIV.img=%#llx) | "
        @"liveWin(hidden=%u lvl=%.0f alpha=%.2f frame=[%.0f,%.0f,%.0f,%.0f]) | "
        @"liveIV(hidden=%u frame=[%.0f,%.0f,%.0f,%.0f])",
        (int)gSB.target.pid, gSB.overlayWinVA, gSB.overlayIVVA, gSB.testBannerVA,
        ovHide, testHide, iconHide, menuHide, bufPtr, bufLen,
        scrData, scrImg, ovIVImg,
        readOvHide, ovLevel, ovAlpha, ovFrame[0], ovFrame[1], ovFrame[2], ovFrame[3],
        readIVHide, ivFrame[0], ivFrame[1], ivFrame[2], ivFrame[3]];
}

void SBOverlayResetState(void) {
    if (gSB.started && gSB.ctrlVA) {
        SBOverlaySetActive(NO);
    }
    memset(&gSB, 0, sizeof(gSB));
    gSBLastStatusStr = nil;
}
