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
#import <pthread.h>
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
    kSBCtrlHideCapture     = 0x18C, // uint8_t BOOL (UITextField.secureTextEntry for capture hiding)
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
    kSBCtrlFrameDirtyRect  = 0x4C0, // CGRect (32 bytes: cropped frame rect in portrait pt)
    kSBCtrlPubSeq          = 0x4E0, // uint64_t (producer-only write sequence)
    kSBCtrlAckSeq          = 0x4E8, // uint64_t (consumer-only acknowledged sequence)
    kSBCtrlScratchPubNum   = 0x4F0, // NSNumber * (consumer scratch)
    kSBCtrlScratchAckNum   = 0x4F8, // NSNumber * (consumer scratch)
    kSBCtrlIsEqualU64      = 0x500, // uint64_t (consumer 1-byte BOOL zero-extended to 8B)
    kSBCtrlChosenOps       = 0x508, // NSArray * (consumer scratch)
    kSBCtrlHidePubSeq      = 0x510, // uint64_t (capture-hide toggle seq)
    kSBCtrlHideAckSeq      = 0x518, // uint64_t (capture-hide ack seq)
    kSBCtrlScratchHidePub  = 0x520, // NSNumber *
    kSBCtrlScratchHideAck  = 0x528, // NSNumber *
    kSBCtrlHideIsEqualU64  = 0x530, // uint64_t
    kSBCtrlChosenHideOps   = 0x538, // NSArray *
    kSBCtrlBumpBase        = 0x580, // bump allocations inside SpringBoard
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
    uint64_t pubSeq;
    uint64_t hidePubSeq;

    uint64_t overlayWinVA;
    uint64_t overlayIVVA;
    uint64_t secFieldVA;
    uint64_t testBannerVA;
    BOOL testOverlayEnabled;
    BOOL hideCapture;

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

static pthread_mutex_t gSBPushLock = PTHREAD_MUTEX_INITIALIZER;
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

static BOOL SBAppendDynamicCallRet(const RCSpringBoardSessionOps *ops,
                                   uint64_t invCls,
                                   uint64_t opsArr,
                                   uint64_t keepAlive,
                                   uint64_t templateTarget,
                                   uint64_t targetSlotVA,
                                   const char *selName,
                                   uint64_t arg0SlotVA,
                                   uint64_t outSlotVA,
                                   NSError **error) {
    uint64_t invCall = SBCreateInv(ops, invCls, templateTarget, selName, keepAlive, error);
    if (!invCall) return NO;
    if (targetSlotVA != 0) {
        if (!SBAppendSlotArgSetter(ops, invCls, opsArr, keepAlive, invCall, "setTarget:", targetSlotVA, 2, error)) {
            return NO;
        }
    }
    if (arg0SlotVA != 0) {
        uint64_t invBindArg0 = SBCreateInv(ops, invCls, invCall, "setArgument:atIndex:", keepAlive, error);
        uint64_t argBoxVA = SBBumpAlloc(8);
        uint64_t idxBoxVA = SBBumpAlloc(8);
        if (!invBindArg0 || !argBoxVA || !idxBoxVA) return NO;
        uint64_t idx2 = 2;
        if (!FFProcMemWriteForTarget(&gSB.target, argBoxVA, &arg0SlotVA, sizeof(arg0SlotVA)) ||
            !FFProcMemWriteForTarget(&gSB.target, idxBoxVA, &idx2, sizeof(idx2))) {
            return NO;
        }
        if (!ops->sendMsg(ops->ctx, invBindArg0, "setArgument:atIndex:", 2, argBoxVA, 2, 0, 0, NULL, error) ||
            !ops->sendMsg(ops->ctx, invBindArg0, "setArgument:atIndex:", 2, idxBoxVA, 3, 0, 0, NULL, error) ||
            !ops->sendMsg(ops->ctx, opsArr, "addObject:", 1, invBindArg0, 0, 0, 0, NULL, error)) {
            return NO;
        }
    }
    if (!ops->sendMsg(ops->ctx, opsArr, "addObject:", 1, invCall, 0, 0, 0, NULL, error)) {
        return NO;
    }
    if (outSlotVA != 0) {
        uint64_t invRet = SBCreateInv(ops, invCls, invCall, "getReturnValue:", keepAlive, error);
        uint64_t outBoxVA = SBBumpAlloc(8);
        if (!invRet || !outBoxVA) return NO;
        if (!FFProcMemWriteForTarget(&gSB.target, outBoxVA, &outSlotVA, sizeof(outSlotVA))) {
            return NO;
        }
        if (!ops->sendMsg(ops->ctx, invRet, "setArgument:atIndex:", 2, outBoxVA, 2, 0, 0, NULL, error) ||
            !ops->sendMsg(ops->ctx, opsArr, "addObject:", 1, invRet, 0, 0, 0, NULL, error)) {
            return NO;
        }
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
    uint64_t tfCls     = ops->nsClass(ops->ctx, "UITextField", error);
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
    uint64_t rlCls     = ops->nsClass(ops->ctx, "NSRunLoop", error);
    SB_CHECK(cfNumberCreateFn && cgColorSpaceCreateFn && cgColorCreateFn &&
             appCls && winCls && viewCls && ivCls && btnCls && lblCls && sliderCls &&
             colorCls && imgCls && dataCls && marrCls && strCls && numCls && panCls &&
             tapCls && invCls && timerCls && rlCls);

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

    // Native iOS secure-capture container (UITextField.secureTextEntry = YES)
    // Always created with secureTextEntry=YES first so UIKit spawns the canvas subview, then synced.
    uint64_t secField = 0, secCanvas = 0, secContainer = overlayWin;
    BOOL initHideCapture = initialSettings.hideFromCapture;
    if (tfCls) {
        if (ops->sendMsg(ops->ctx, tfCls, "new", 0, 0, 0, 0, 0, &secField, error) && secField) {
            SB_CHECK(SBKeep(ops, keepAlive, secField, error));
            ops->sendMsg(ops->ctx, secField, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, secField, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, secField, "setEnabled:", 1, 0, 0, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, secField, "setClipsToBounds:", 1, 0, 0, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, secField, "setAutoresizingMask:", 1, 18, 0, 0, 0, NULL, error); // FlexibleWidth | FlexibleHeight
            ops->sendMsg(ops->ctx, secField, "setContentVerticalAlignment:", 1, 3, 0, 0, 0, NULL, error); // Fill
            ops->sendMsg(ops->ctx, secField, "setSecureTextEntry:", 1, 1, 0, 0, 0, NULL, error);
            SBSetLayerBoundsAndPos(ops, secField, cfNumberCreateFn, keepAlive, numCache, portW * 0.5, portH * 0.5, portW, portH, NULL);
            ops->sendMsg(ops->ctx, overlayWin, "addSubview:", 1, secField, 0, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, secField, "layoutIfNeeded", 0, 0, 0, 0, 0, NULL, error);
            uint64_t subviews = 0;
            ops->sendMsg(ops->ctx, secField, "subviews", 0, 0, 0, 0, 0, &subviews, error);
            if (subviews) ops->sendMsg(ops->ctx, subviews, "firstObject", 0, 0, 0, 0, 0, &secCanvas, error);
            if (secCanvas) {
                SB_CHECK(SBKeep(ops, keepAlive, secCanvas, error));
                ops->sendMsg(ops->ctx, secCanvas, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
                ops->sendMsg(ops->ctx, secCanvas, "setClipsToBounds:", 1, 0, 0, 0, 0, NULL, error);
                ops->sendMsg(ops->ctx, secCanvas, "setAutoresizingMask:", 1, 18, 0, 0, 0, NULL, error);
                SBSetLayerBoundsAndPos(ops, secCanvas, cfNumberCreateFn, keepAlive, numCache, portW * 0.5, portH * 0.5, portW, portH, NULL);
                secContainer = secCanvas;
            }
            if (!initHideCapture) {
                ops->sendMsg(ops->ctx, secField, "setSecureTextEntry:", 1, 0, 0, 0, 0, NULL, error);
            }
        }
    }
    SB_CHECK(ops->sendMsg(ops->ctx, secContainer, "addSubview:", 1, overlayIV, 0, 0, 0, NULL, error));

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
    SB_CHECK(ops->sendMsg(ops->ctx, secContainer, "addSubview:", 1, testBanner, 0, 0, 0, NULL, error));

    gSB.overlayWinVA = overlayWin;
    gSB.overlayIVVA = overlayIV;
    gSB.secFieldVA = secField;
    gSB.testBannerVA = testBanner;
    gSB.hideCapture = initHideCapture;

        if (secField) {
            uint64_t sfLayer = 0;
            hasAllows = 0;
            if (ops->sendMsg(ops->ctx, secField, "layer", 0, 0, 0, 0, 0, &sfLayer, error) && sfLayer) {
                if (ops->sendMsg(ops->ctx, sfLayer, "respondsToSelector:", 1, allowsHitSel, 0, 0, 0, &hasAllows, error) && (hasAllows & 0xff)) {
                    ops->sendMsg(ops->ctx, sfLayer, "setAllowsHitTesting:", 1, 0, 0, 0, 0, NULL, error);
                }
            }
        }
        if (secCanvas) {
            uint64_t scLayer = 0;
            hasAllows = 0;
            if (ops->sendMsg(ops->ctx, secCanvas, "layer", 0, 0, 0, 0, 0, &scLayer, error) && scLayer) {
                if (ops->sendMsg(ops->ctx, scLayer, "respondsToSelector:", 1, allowsHitSel, 0, 0, 0, &hasAllows, error) && (hasAllows & 0xff)) {
                    ops->sendMsg(ops->ctx, scLayer, "setAllowsHitTesting:", 1, 0, 0, 0, 0, NULL, error);
                }
            }
        }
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

    SB_LOG(@"[SB] 2/3 Đã tạo Overlay ESP nền trên SpringBoard (xuyên chạm)");
    if (ops->phasePause) SB_CHECK(ops->phasePause(ops->ctx, @"astra-phase-1", error));

    // 5. Initialize shared control slots cleanly (overlayWin stays attached & touch-passthrough with transparent 1x1 PNG)
    SB_PROG(0.84f, @"Đang gắn luồng hiển thị ESP 60Hz siêu mượt...");
    uint8_t bTrue = 1, bFalse = 0;
    uint64_t initBufLen = gSB.blankPngLen;
    gSB.lastAppliedRot = 0.0;
    gSB.lastEffOri = 1;
    gSB.pubSeq = 1;
    uint64_t initPubSeq = 1;
    uint64_t initAckSeq = 0;
    CGRect initDirtyRect = CGRectMake(0.0, 0.0, portW, portH);

    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufLen, &initBufLen, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFrameDirtyRect, &initDirtyRect, sizeof(initDirtyRect)));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlPubSeq, &initPubSeq, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlAckSeq, &initAckSeq, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &bTrue, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconHidden, &bTrue, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &bFalse, 1));
    uint8_t bHideCap = initHideCapture ? 1 : 0;
    gSB.hidePubSeq = 0;
    uint64_t zeroSeq = 0;
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &bTrue, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlHideCapture, &bHideCap, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlHidePubSeq, &zeroSeq, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlHideAckSeq, &zeroSeq, 8));

    // 6. Sequence-gated VSync display-link pipeline (`branchTable = @[frameOps, noopOps]`)
    uint64_t zeroNum = 0, frameOps = 0, noopOps = 0, branchTable = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, numCls, "numberWithUnsignedLongLong:", 1, 0, 0, 0, 0, &zeroNum, error) && zeroNum);
    SB_CHECK(SBKeep(ops, keepAlive, zeroNum, error));
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &frameOps, error) && frameOps);
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &noopOps, error) && noopOps);
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &branchTable, error) && branchTable);
    SB_CHECK(SBKeep(ops, keepAlive, frameOps, error));
    SB_CHECK(SBKeep(ops, keepAlive, noopOps, error));
    SB_CHECK(SBKeep(ops, keepAlive, branchTable, error));
    SB_CHECK(ops->sendMsg(ops->ctx, branchTable, "addObject:", 1, frameOps, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, branchTable, "addObject:", 1, noopOps, 0, 0, 0, NULL, error));

    // 6a. `frameOps`: runs only when kSBCtrlPubSeq != kSBCtrlAckSeq
    SB_CHECK(SBAppendDynamicCallRet(ops, invCls, frameOps, keepAlive,
                                    zeroNum, gSB.ctrlVA + kSBCtrlScratchPubNum,
                                    "unsignedLongLongValue", 0, gSB.ctrlVA + kSBCtrlAckSeq, error));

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

    SB_CHECK(ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invDataBindPtr, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invDataBindLen, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invData, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invDataRet, 0, 0, 0, NULL, error));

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

    SB_CHECK(ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invImgBind, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invImg, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invImgRet, 0, 0, 0, NULL, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, frameOps, keepAlive, overlayIV, "setFrame:", gSB.ctrlVA + kSBCtrlFrameDirtyRect, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, frameOps, keepAlive, overlayIV, "setImage:", gSB.ctrlVA + kSBCtrlScratchImgPtr, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, frameOps, keepAlive, overlayWin, "setHidden:", gSB.ctrlVA + kSBCtrlOverlayHidden, 2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, frameOps, keepAlive, testBanner, "setHidden:", gSB.ctrlVA + kSBCtrlTestHidden, 2, error));

    // Separate sequence-gated branch for capture-hiding toggle so UITextField.setSecureTextEntry:
    // is NEVER invoked on 60Hz PNG frames (avoids UITextField layoutSubviews churn).
    if (secField) {
        uint64_t hideCapOps = 0, hideBranchTable = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &hideCapOps, error) && hideCapOps);
        SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &hideBranchTable, error) && hideBranchTable);
        SB_CHECK(SBKeep(ops, keepAlive, hideCapOps, error));
        SB_CHECK(SBKeep(ops, keepAlive, hideBranchTable, error));
        SB_CHECK(ops->sendMsg(ops->ctx, hideBranchTable, "addObject:", 1, hideCapOps, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, hideBranchTable, "addObject:", 1, noopOps, 0, 0, 0, NULL, error));

        SB_CHECK(SBAppendDynamicCallRet(ops, invCls, hideCapOps, keepAlive,
                                        zeroNum, gSB.ctrlVA + kSBCtrlScratchHidePub,
                                        "unsignedLongLongValue", 0, gSB.ctrlVA + kSBCtrlHideAckSeq, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, hideCapOps, keepAlive, secField,
                                       "setSecureTextEntry:", gSB.ctrlVA + kSBCtrlHideCapture, 2, error));

        SB_CHECK(SBAppendDynamicCallRet(ops, invCls, tickOps, keepAlive,
                                        numCls, 0,
                                        "numberWithUnsignedLongLong:",
                                        gSB.ctrlVA + kSBCtrlHidePubSeq,
                                        gSB.ctrlVA + kSBCtrlScratchHidePub, error));
        SB_CHECK(SBAppendDynamicCallRet(ops, invCls, tickOps, keepAlive,
                                        numCls, 0,
                                        "numberWithUnsignedLongLong:",
                                        gSB.ctrlVA + kSBCtrlHideAckSeq,
                                        gSB.ctrlVA + kSBCtrlScratchHideAck, error));
        SB_CHECK(SBAppendDynamicCallRet(ops, invCls, tickOps, keepAlive,
                                        zeroNum, gSB.ctrlVA + kSBCtrlScratchHidePub,
                                        "isEqualToNumber:",
                                        gSB.ctrlVA + kSBCtrlScratchHideAck,
                                        gSB.ctrlVA + kSBCtrlHideIsEqualU64, error));
        SB_CHECK(SBAppendDynamicCallRet(ops, invCls, tickOps, keepAlive,
                                        hideBranchTable, 0,
                                        "objectAtIndex:",
                                        gSB.ctrlVA + kSBCtrlHideIsEqualU64,
                                        gSB.ctrlVA + kSBCtrlChosenHideOps, error));

        uint64_t invRunHideOps = SBCreateInv(ops, invCls, hideCapOps, "makeObjectsPerformSelector:", keepAlive, error);
        uint64_t hideSelBoxVA = SBBumpAlloc(8);
        uint64_t hideInvokeSel = ops->sel(ops->ctx, "invoke");
        SB_CHECK(invRunHideOps && hideSelBoxVA && hideInvokeSel);
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, hideSelBoxVA, &hideInvokeSel, sizeof(hideInvokeSel)));
        SB_CHECK(ops->sendMsg(ops->ctx, invRunHideOps, "setArgument:atIndex:", 2, hideSelBoxVA, 2, 0, 0, NULL, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, invRunHideOps, "setTarget:", gSB.ctrlVA + kSBCtrlChosenHideOps, 2, error));
        SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invRunHideOps, 0, 0, 0, NULL, error));
    }

    // 6b. `tickOps`: sequence compare (`pubSeq == ackSeq` -> `noopOps` : `frameOps`) + orientation readback
    SB_CHECK(SBAppendDynamicCallRet(ops, invCls, tickOps, keepAlive,
                                    numCls, 0,
                                    "numberWithUnsignedLongLong:",
                                    gSB.ctrlVA + kSBCtrlPubSeq,
                                    gSB.ctrlVA + kSBCtrlScratchPubNum, error));
    SB_CHECK(SBAppendDynamicCallRet(ops, invCls, tickOps, keepAlive,
                                    numCls, 0,
                                    "numberWithUnsignedLongLong:",
                                    gSB.ctrlVA + kSBCtrlAckSeq,
                                    gSB.ctrlVA + kSBCtrlScratchAckNum, error));
    SB_CHECK(SBAppendDynamicCallRet(ops, invCls, tickOps, keepAlive,
                                    zeroNum, gSB.ctrlVA + kSBCtrlScratchPubNum,
                                    "isEqualToNumber:",
                                    gSB.ctrlVA + kSBCtrlScratchAckNum,
                                    gSB.ctrlVA + kSBCtrlIsEqualU64, error));
    SB_CHECK(SBAppendDynamicCallRet(ops, invCls, tickOps, keepAlive,
                                    branchTable, 0,
                                    "objectAtIndex:",
                                    gSB.ctrlVA + kSBCtrlIsEqualU64,
                                    gSB.ctrlVA + kSBCtrlChosenOps, error));

    uint64_t tickInvokeSel = ops->sel(ops->ctx, "invoke");
    uint64_t selBoxVA = SBBumpAlloc(8);
    SB_CHECK(tickInvokeSel && selBoxVA);
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, selBoxVA, &tickInvokeSel, sizeof(tickInvokeSel)));

    uint64_t invRunOps = SBCreateInv(ops, invCls, frameOps, "makeObjectsPerformSelector:", keepAlive, error);
    SB_CHECK(invRunOps);
    SB_CHECK(ops->sendMsg(ops->ctx, invRunOps, "setArgument:atIndex:", 2, selBoxVA, 2, 0, 0, NULL, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, invRunOps, "setTarget:", gSB.ctrlVA + kSBCtrlChosenOps, 2, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invRunOps, 0, 0, 0, NULL, error));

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

    // 7. Master invocation driven by proven 60Hz NSTimer on CFRunLoopGetMain (kCFRunLoopCommonModes)
    // Combined with branchTable sequence-gate (`pubSeq == ackSeq` -> noopOps), idle ticks do zero PNG work
    // while reliably running in SpringBoard behind fullscreen Metal games on iOS 18.
    uint64_t masterInv = SBCreateInv(ops, invCls, tickOps, "makeObjectsPerformSelector:", keepAlive, error);
    SB_CHECK(masterInv);
    SB_CHECK(ops->sendMsg(ops->ctx, masterInv, "setArgument:atIndex:", 2, selBoxVA, 2, 0, 0, NULL, error));

    SB_PROG(0.95f, @"Đang gắn timer ESP 60Hz (SeqGate) trên SpringBoard...");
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
    } else {
        uint64_t mainNSRL = 0;
        if (ops->sendMsg(ops->ctx, rlCls, "mainRunLoop", 0, 0, 0, 0, 0, &mainNSRL, error) && mainNSRL) {
            uint64_t modeObj = rlCommonModes ?: SBMakeStr(ops, strCls, keepAlive, "kCFRunLoopCommonModes", error);
            if (modeObj) {
                ops->sendMsg(ops->ctx, mainNSRL, "addTimer:forMode:", 2, timerObj, modeObj, 0, 0, NULL, error);
            }
        }
    }

    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setHidden:", 1, 0, 0, 0, 0, NULL, error));
    SB_PROG(1.00f, @"Hoàn tất! ESP Overlay 60Hz đã sẵn sàng.");
    SB_LOG(@"[SB] 3/3 Hoàn tất! Overlay ESP 60Hz (SeqGate) đã sẵn sàng.");
    (void)initialSettings; (void)symCfgCls; (void)btnCls; (void)sliderCls; (void)panCls; (void)tapCls;
    (void)eventQueue; (void)whiteCol; (void)cyanCol; (void)cardBg; (void)iconBg; (void)rowBgCol; (void)rowOnBgCol;
    (void)fovCardBg; (void)borderCol; (void)dividerCol; (void)closeBg; (void)closeFg; (void)segTrackBg;
    (void)presetBg; (void)activeBg; (void)closeBorderCGCol; (void)pillBorderCGCol; (void)fontTitle; (void)fontSmall; (void)fontTiny;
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

static void _SBOverlayPublishSeqLocked(void) {
    uint64_t nextSeq = ++gSB.pubSeq;
    if (nextSeq == 0) nextSeq = ++gSB.pubSeq;
    FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlPubSeq, &nextSeq, sizeof(nextSeq));
}

static void _SBOverlayPushPNGFrameLocked(NSData *pngData, CGRect dirtyFramePt) {
    if (!gSB.started || !gSB.ctrlVA) return;
    CGSize bounds = (gSB.portraitBounds.width > 1.0 && gSB.portraitBounds.height > 1.0)
        ? gSB.portraitBounds : CGSizeMake(390.0, 844.0);

    if (!pngData || pngData.length == 0 || pngData.length > kSBFrameCapacity || !gSB.active) {
        int slot = gSB.writeSlot & 1;
        uint64_t dstVA = gSB.frameBytesVA[slot];
        if (gSB.active && dstVA && gSB.blankPngLen > 0 &&
            FFProcMemWriteNoReadbackForTarget(&gSB.target, dstVA, gSB.blankPngBytes, gSB.blankPngLen)) {
            struct {
                uint64_t ptr;
                uint64_t len;
            } bufMeta = {dstVA, (uint64_t)gSB.blankPngLen};
            CGRect blankRect = CGRectMake(0.0, 0.0, 1.0, 1.0);
            uint8_t ovHide = 0;
            FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufPtr, &bufMeta, sizeof(bufMeta));
            FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFrameDirtyRect, &blankRect, sizeof(blankRect));
            FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
            _SBOverlayPublishSeqLocked();
            gSB.writeSlot = slot ^ 1;
            return;
        }
        uint8_t ovHide = gSB.testOverlayEnabled && gSB.active ? 0 : 1;
        uint64_t zeroLen = 0;
        CGRect fullRect = CGRectMake(0.0, 0.0, bounds.width, bounds.height);
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufLen, &zeroLen, 8);
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFrameDirtyRect, &fullRect, sizeof(fullRect));
        _SBOverlayPublishSeqLocked();
        return;
    }

    int slot = gSB.writeSlot & 1;
    uint64_t dstVA = gSB.frameBytesVA[slot];
    if (!dstVA) return;

    BOOL wrote = FFProcMemWriteNoReadbackForTarget(&gSB.target, dstVA, pngData.bytes, pngData.length);
    if (!wrote) {
        // Retry alternate slot in case one buffer's pages were evicted
        slot ^= 1;
        dstVA = gSB.frameBytesVA[slot];
        wrote = dstVA && FFProcMemWriteNoReadbackForTarget(&gSB.target, dstVA, pngData.bytes, pngData.length);
    }
    if (wrote) {
        CGRect framePt = dirtyFramePt;
        if (CGRectIsNull(framePt) || CGRectIsEmpty(framePt) ||
            !isfinite(framePt.origin.x) || !isfinite(framePt.origin.y) ||
            !isfinite(framePt.size.width) || !isfinite(framePt.size.height)) {
            framePt = CGRectMake(0.0, 0.0, bounds.width, bounds.height);
        }
        struct {
            uint64_t ptr;
            uint64_t len;
        } bufMeta = {dstVA, (uint64_t)pngData.length};
        uint8_t ovHide = 0;
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufPtr, &bufMeta, sizeof(bufMeta));
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFrameDirtyRect, &framePt, sizeof(framePt));
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
        _SBOverlayPublishSeqLocked();
        gSB.writeSlot = slot ^ 1;
    }
}

void SBOverlaySetActive(BOOL active) {
    pthread_mutex_lock(&gSBPushLock);
    if (!gSB.started || !gSB.ctrlVA) {
        pthread_mutex_unlock(&gSBPushLock);
        return;
    }
    gSB.active = active;
    uint8_t iconHide = active ? 0 : 1;
    uint8_t menuHide = active ? (gSB.menuOpen ? 0 : 1) : 1;
    uint8_t ovHide = active ? 0 : 1;
    uint8_t testHide = (active && gSB.testOverlayEnabled) ? 0 : 1;
    FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconHidden, &iconHide, 1);
    FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &menuHide, 1);
    FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &testHide, 1);
    FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
    if (!active) {
        _SBOverlayPushPNGFrameLocked(nil, CGRectZero);
    } else {
        _SBOverlayPublishSeqLocked();
    }
    pthread_mutex_unlock(&gSBPushLock);
}

void SBOverlayPushPNGFrame(NSData * _Nullable pngData, CGRect dirtyFramePt) {
    pthread_mutex_lock(&gSBPushLock);
    _SBOverlayPushPNGFrameLocked(pngData, dirtyFramePt);
    pthread_mutex_unlock(&gSBPushLock);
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

BOOL SBOverlayIsInteracting(void) {
    return NO;
}

void SBOverlaySetOrientationMode(SBOrientationMode mode) {
    gSB.orientationMode = mode;
}

void SBOverlayPollAndSync(FFHUDSettings *ioSettings,
                          BOOL gameAttached,
                          BOOL inMatch,
                          int32_t enemyCount,
                          NSString *statusSummary,
                          SBLiveHUDState *outState) {
    (void)inMatch;
    (void)enemyCount;
    (void)statusSummary;
    if (!gSB.started || !gSB.ctrlVA || !ioSettings) {
        if (outState) {
            memset(outState, 0, sizeof(*outState));
            outState->portraitBounds = gSB.portraitBounds.width > 0 ? gSB.portraitBounds : CGSizeMake(390, 844);
            outState->logicalScreenSize = outState->portraitBounds;
            outState->effectiveOrientation = 1;
        }
        return;
    }

    int64_t devOri = 0;
    FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlDeviceOri, &devOri, sizeof(devOri));
    NSInteger effOri = SBResolveEffectiveOrientation(gSB.orientationMode, devOri, gameAttached);

    BOOL wantHideCap = ioSettings->hideFromCapture;
    if (wantHideCap != gSB.hideCapture) {
        pthread_mutex_lock(&gSBPushLock);
        gSB.hideCapture = wantHideCap;
        uint8_t bHideCap = wantHideCap ? 1 : 0;
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlHideCapture, &bHideCap, 1);
        uint64_t nextHideSeq = ++gSB.hidePubSeq;
        if (nextHideSeq == 0) nextHideSeq = ++gSB.hidePubSeq;
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlHidePubSeq, &nextHideSeq, sizeof(nextHideSeq));
        pthread_mutex_unlock(&gSBPushLock);
    }
    CGSize logicalSz = (effOri == 3 || effOri == 4)
        ? CGSizeMake(gSB.portraitBounds.height, gSB.portraitBounds.width)
        : gSB.portraitBounds;

    if (outState) {
        outState->isActive = YES;
        outState->menuOpen = NO;
        outState->orientationMode = gSB.orientationMode;
        outState->effectiveOrientation = effOri;
        outState->portraitBounds = gSB.portraitBounds;
        outState->logicalScreenSize = logicalSz;
        outState->sliderFOV = ioSettings->wideCamFOV;
        outState->sliderFOVChanged = NO;
        outState->settingsChanged = NO;
    }
}

void SBOverlaySetTestOverlay(BOOL enabled) {
    pthread_mutex_lock(&gSBPushLock);
    gSB.testOverlayEnabled = enabled;
    if (!gSB.started || !gSB.ctrlVA) {
        pthread_mutex_unlock(&gSBPushLock);
        return;
    }
    uint8_t testHide = (gSB.active && enabled) ? 0 : 1;
    FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &testHide, 1);
    if (gSB.active && enabled) {
        uint8_t ovHide = 0;
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
    }
    _SBOverlayPublishSeqLocked();
    pthread_mutex_unlock(&gSBPushLock);
}

NSString *SBOverlayReadbackDiagnostics(void) {
    if (!gSB.started || !gSB.ctrlVA) {
        return @"[SB-READBACK] chưa khởi tạo SpringBoard overlay";
    }
    uint8_t dump[0x520] = {0};
    if (!FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA, dump, sizeof(dump))) {
        return [NSString stringWithFormat:@"[SB-READBACK] đọc ctrlVA=%#llx thất bại", gSB.ctrlVA];
    }
    uint64_t bufPtr = 0, bufLen = 0, scrData = 0, scrImg = 0, pubSeq = 0, ackSeq = 0;
    uint8_t menuHide = 0, iconHide = 0, ovHide = 0, testHide = 0;
    double dirtyRect[4] = {0};
    memcpy(&bufPtr,   dump + kSBCtrlActiveBufPtr,   8);
    memcpy(&bufLen,   dump + kSBCtrlActiveBufLen,   8);
    memcpy(&scrData,  dump + kSBCtrlScratchDataPtr, 8);
    memcpy(&scrImg,   dump + kSBCtrlScratchImgPtr,  8);
    menuHide = dump[kSBCtrlMenuHidden];
    iconHide = dump[kSBCtrlIconHidden];
    ovHide   = dump[kSBCtrlOverlayHidden];
    testHide = dump[kSBCtrlTestHidden];
    memcpy(dirtyRect, dump + kSBCtrlFrameDirtyRect, 32);
    memcpy(&pubSeq,   dump + kSBCtrlPubSeq,         8);
    memcpy(&ackSeq,   dump + kSBCtrlAckSeq,         8);

    return [NSString stringWithFormat:
        @"[SB-READBACK] sbPID=%d win=%#llx iv=%#llx testView=%#llx | "
        @"slot(ovHide=%u testHide=%u iconHide=%u menuHide=%u buf=%#llx len=%llu) | "
        @"sync(pub=%llu ack=%llu dirty=[%.0f,%.0f,%.0f,%.0f] scrData=%#llx scrImg=%#llx)",
        (int)gSB.target.pid, gSB.overlayWinVA, gSB.overlayIVVA, gSB.testBannerVA,
        ovHide, testHide, iconHide, menuHide, bufPtr, bufLen,
        pubSeq, ackSeq, dirtyRect[0], dirtyRect[1], dirtyRect[2], dirtyRect[3],
        scrData, scrImg];
}

void SBOverlayResetState(void) {
    pthread_mutex_lock(&gSBPushLock);
    if (gSB.started && gSB.ctrlVA) {
        gSB.active = NO;
        uint8_t iconHide = 1, menuHide = 1, ovHide = 1, testHide = 1;
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconHidden, &iconHide, 1);
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &menuHide, 1);
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &testHide, 1);
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
        _SBOverlayPushPNGFrameLocked(nil, CGRectZero);
    }
    memset(&gSB, 0, sizeof(gSB));
    gSBLastStatusStr = nil;
    pthread_mutex_unlock(&gSBPushLock);
}
