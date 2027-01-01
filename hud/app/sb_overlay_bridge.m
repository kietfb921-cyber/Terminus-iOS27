#import "sb_overlay_bridge.h"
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
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <math.h>
#import <pthread.h>
#import <stddef.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

static const size_t kSBCtrlArenaSize = 32768; // control slots + bump pointer boxes

// Fixed control arena (`gSB.ctrlVA`)
enum {
    kSBCtrlOverlayHidden   = 0x000, // uint8_t BOOL (overlayWin.hidden)
    kSBCtrlTestHidden      = 0x004, // uint8_t BOOL (testBanner.hidden)
    kSBCtrlHideCapture     = 0x008, // uint8_t BOOL (UITextField.secureTextEntry)
    kSBCtrlDeviceOri       = 0x010, // int64_t (`UIInterfaceOrientation`)

    kSBCtrlPubSeq          = 0x020, // uint64_t (producer write sequence)
    kSBCtrlAckSeq          = 0x028, // uint64_t (consumer acknowledged sequence)
    kSBCtrlScratchPubNum   = 0x030, // NSNumber *
    kSBCtrlScratchAckNum   = 0x038, // NSNumber *
    kSBCtrlIsEqualU64      = 0x040, // uint64_t (1 = equal/skip, 0 = run frameOps)
    kSBCtrlChosenOps       = 0x048, // NSArray *

    kSBCtrlHidePubSeq      = 0x050, // uint64_t
    kSBCtrlHideAckSeq      = 0x058, // uint64_t
    kSBCtrlScratchHidePub  = 0x060, // NSNumber *
    kSBCtrlScratchHideAck  = 0x068, // NSNumber *
    kSBCtrlHideIsEqualU64  = 0x070, // uint64_t
    kSBCtrlChosenHideOps   = 0x078, // NSArray *

    kSBCtrlZero16B         = 0x080, // 16 bytes zero (for CGSizeZero)
    kSBCtrlConstFalse8     = 0x090, // 8 bytes zero (BOOL NO)
    kSBCtrlConstTrue8      = 0x098, // 8 bytes {1, 0...} (BOOL YES)
    kSBCtrlIdx2Const       = 0x0A0, // uint64_t 2
    kSBCtrlIdx3Const       = 0x0A8, // uint64_t 3
    kSBCtrlIdx4Const       = 0x0B0, // uint64_t 4

    kSBCtrlTempCStr        = 0x100, // char[256]
    kSBCtrlBumpBase        = 0x240, // pointer/const boxes up to kSBCtrlArenaSize
};

typedef struct {
    CGRect bounds;
    double cornerRadius;
    uint64_t borderCGCol;
    CGRect innerBounds;
} SBFovDummy;

// Shared Vector Geometry Arena (`gSB.vecVA`, exact layout shared by offsetof)
typedef struct {
    CGRect canvasBounds;            // {0, 0, logicalW, logicalH}
    CGAffineTransform canvasTx;     // rotation for Portrait / LandscapeLeft / LandscapeRight
    uint8_t espRootHidden;          // 0 or 1

    uint8_t fovHidden;              // 0 or 1 (controls both fovOuter & fovInner)
    uint8_t headerHidden;           // 0 or 1
    uint8_t boxesGroupHidden;       // 0 or 1
    uint8_t hpGroupHidden;          // 0 or 1
    uint8_t namesGroupHidden;       // 0 or 1
    uint8_t distsGroupHidden;       // 0 or 1
    uint8_t tracersGroupHidden;     // 0 or 1
    uint8_t skelGroupHidden;        // 0 or 1
    uint64_t skelGroupSkipIdx;      // 0ULL = active skeleton, 1ULL = skip all skeleton ops
    uint64_t skelGroupChosenOps;
    uint64_t skelChunkSkipIdx[5];   // 5 chunks x 12 segments = 60
    uint64_t skelChunkChosenOps[5];

    CGRect fovOuterFrame;
    double fovOuterCornerRadius;
    CGRect fovFrame;
    double fovCornerRadius;
    uint64_t fovBorderCGCol;

    uint64_t headerDirtyIdx;        // 0ULL = rebuild NSString, 1ULL = skip
    uint64_t headerStrScratch;
    uint64_t headerChosenOps;
    CGPoint headerPos;
    char headerCStr[32];

    struct {
        uint64_t skipSlotIdx;       // 0ULL = active (run showOps), 1ULL = inactive (run hideOps)
        uint64_t chosenSlotOps;
        uint8_t boxHidden;          // 0 or 1
        uint8_t tracerHidden;       // 0 or 1
        uint64_t hpFillCGCol;
        CGRect boxOuterFrame;
        CGRect boxInnerFrame;
        CGRect hpTrackFrame;
        CGRect hpFillFrame;
        CGPoint namePos;
        CGPoint distPos;
        CGRect tracerBounds;        // {0, 0, len, 2.3}
        CGAffineTransform tracerTx; // {cos, sin, -sin, cos, midX, midY}
        uint64_t nameDirtyIdx;      // 0ULL = rebuild, 1ULL = skip
        uint64_t nameStrScratch;
        uint64_t nameChosenOps;
        char nameCStr[32];
        uint64_t distDirtyIdx;      // 0ULL = rebuild, 1ULL = skip
        uint64_t distStrScratch;
        uint64_t distChosenOps;
        char distCStr[16];
    } enemies[HUD_MAX_ESP_ENEMIES];

    struct {
        uint8_t hidden;             // 0 or 1
        uint64_t bgCGCol;
        CGRect bounds;              // {0, 0, len, 2.4}
        CGAffineTransform tx;       // {cos, sin, -sin, cos, midX, midY}
    } skel[HUD_MAX_SKEL_SEGS];
} SBVectorArenaLayout;

static struct {
    BOOL started;
    BOOL active;

    FFTargetProcessInfo target;

    CGSize portraitBounds;
    CGFloat screenScale;
    uint64_t ctrlVA;
    uint64_t vecVA;
    uint64_t bumpCursor;
    uint64_t pubSeq;
    uint64_t hidePubSeq;
    uint32_t rpcCount;

    uint64_t overlayWinVA;
    uint64_t secFieldVA;
    uint64_t testBannerVA;
    uint64_t espRootLayerVA;
    BOOL testOverlayEnabled;
    BOOL hideCapture;

    // SpringBoard CGColorRef palette for GPU layers
    uint64_t cgColBlack;
    uint64_t cgColWhite;
    uint64_t cgColRedBright;
    uint64_t cgColHpGreen;
    uint64_t cgColHpOrange;
    uint64_t cgColHpYellow;
    uint64_t cgColHpRed;

    // Cached KVC keys
    uint64_t kCornerRadius;
    uint64_t kBorderWidth;
    uint64_t kContentsScale;
    uint64_t kFontSize;
    uint64_t kShadowOpacity;
    uint64_t kShadowRadius;

    // Cached NSMethodSignatures + SELs
    uint64_t invCls, marrCls, strCls;
    uint64_t sigSetArg, sigGetRet, sigSetTarget, sigObjAtIdx, sigMakePerf;
    uint64_t sigSetFrame, sigSetBounds, sigSetPos, sigSetHidden, sigSetTx;
    uint64_t sigSetBgCol, sigSetBorderCol, sigSetRadius, sigSetStr, sigStrUtf8, sigUllVal;
    uint64_t selInvoke, selSetArg, selSetTarget;

    SBOrientationMode orientationMode;
    FFHUDSettings lastSyncedSettings;
    BOOL hasSyncedSettings;
} gSB;

static SBVectorArenaLayout gVecShadow;
static BOOL gVecShadowValid = NO;
static pthread_mutex_t gSBPushLock = PTHREAD_MUTEX_INITIALIZER;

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

static void SBResolveScreenMetrics(CGSize *outScreenSize, CGFloat *outScale) {
    UIWindowScene *scene = SBActiveForegroundScene();
    if (outScreenSize) {
        *outScreenSize = scene ? scene.screen.bounds.size : CGSizeMake(390.0, 844.0);
    }
    if (outScale) {
        CGFloat sc = scene ? scene.screen.scale : [UIScreen mainScreen].scale;
        *outScale = (sc >= 1.0 && sc <= 4.0) ? sc : 3.0;
    }
}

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

static BOOL SBMaybePhasePause(const RCSpringBoardSessionOps *ops, NSError **error) {
    gSB.rpcCount++;
    if (ops->phasePause && (gSB.rpcCount % 160U) == 0U) {
        return ops->phasePause(ops->ctx, @"astra-phase", error);
    }
    return YES;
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
    if (!cfNumberCreateFn) return 0;
    double dval = val;
    if (!FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTempCStr, &dval, sizeof(dval))) {
        return 0;
    }
    uint64_t num = 0;
    uint64_t args[3] = {0, (uint64_t)kCFNumberDoubleType, gSB.ctrlVA + kSBCtrlTempCStr};
    if (!ops->callFn(ops->ctx, cfNumberCreateFn, 3, args, &num, error) || !num) return 0;
    if ((key || keepAlive) && !SBKeep(ops, keepAlive, num, error)) return 0;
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
        SBKeep(ops, keepAlive, cgCol, error);
        *outCGColor = cgCol;
    }
    if (cgColorReleaseFn) {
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

static BOOL SBSetLayerKVCNum(const RCSpringBoardSessionOps *ops,
                             uint64_t layer,
                             uint64_t cfNumberCreateFn,
                             uint64_t keepAlive,
                             NSMutableDictionary<NSString *, NSNumber *> *numCache,
                             uint64_t keyStr,
                             double val,
                             NSError **error) {
    uint64_t num = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, val, error);
    return num && ops->sendMsg(ops->ctx, layer, "setValue:forKey:", 2, num, keyStr, 0, 0, NULL, error);
}

static BOOL SBSetLayerBoundsAndPos(const RCSpringBoardSessionOps *ops,
                                   uint64_t viewOrLayerObj,
                                   BOOL isView,
                                   uint64_t cfNumberCreateFn,
                                   uint64_t keepAlive,
                                   NSMutableDictionary<NSString *, NSNumber *> *numCache,
                                   uint64_t kBW, uint64_t kBH, uint64_t kPX, uint64_t kPY,
                                   double cx, double cy, double w, double h,
                                   NSError **error) {
    uint64_t layer = viewOrLayerObj;
    if (isView) {
        layer = 0;
        if (!ops->sendMsg(ops->ctx, viewOrLayerObj, "layer", 0, 0, 0, 0, 0, &layer, error) || !layer) return NO;
    }
    uint64_t nW = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, w, error);
    uint64_t nH = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, h, error);
    uint64_t nX = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, cx, error);
    uint64_t nY = SBMakeNum(ops, cfNumberCreateFn, keepAlive, numCache, cy, error);
    if (!nW || !nH || !nX || !nY) return NO;
    return ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nW, kBW, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nH, kBH, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nX, kPX, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nY, kPY, 0, 0, NULL, error);
}

static uint64_t SBCreateInvSig(const RCSpringBoardSessionOps *ops,
                               uint64_t sig,
                               uint64_t target,
                               const char *selName,
                               NSError **error) {
    uint64_t selPtr = ops->sel(ops->ctx, selName);
    if (!sig || !selPtr) return 0;
    uint64_t inv = 0;
    if (!ops->sendMsg(ops->ctx, gSB.invCls, "invocationWithMethodSignature:", 1, sig, 0, 0, 0, &inv, error) || !inv) {
        return 0;
    }
    if (!ops->sendMsg(ops->ctx, inv, "setTarget:", 1, target, 0, 0, 0, NULL, error) ||
        !ops->sendMsg(ops->ctx, inv, "setSelector:", 1, selPtr, 0, 0, 0, NULL, error)) {
        return 0;
    }
    SB_CHECK(SBMaybePhasePause(ops, error));
    return inv;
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
    if (keepAlive && !SBKeep(ops, keepAlive, inv, error)) return 0;
    return inv;
}

/// Appends an invocation whose argument at `argIndex` (typically 2) is dynamically loaded from `slotVA` every tick.
static BOOL SBAppendSlotArgSetter(const RCSpringBoardSessionOps *ops,
                                  uint64_t sigMain,
                                  uint64_t opsArr,
                                  uint64_t target,
                                  const char *selName,
                                  uint64_t slotVA,
                                  uint64_t idxConstBoxVA,
                                  NSError **error) {
    uint64_t invMain = SBCreateInvSig(ops, sigMain, target, selName, error);
    if (!invMain) return NO;
    uint64_t invBind = SBCreateInvSig(ops, gSB.sigSetArg, invMain, "setArgument:atIndex:", error);
    if (!invBind) return NO;
    uint64_t slotBoxVA = SBBumpAlloc(8);
    if (!slotBoxVA || !idxConstBoxVA) return NO;
    if (!FFProcMemWriteForTarget(&gSB.target, slotBoxVA, &slotVA, sizeof(slotVA))) return NO;
    return ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, slotBoxVA, 2, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, invBind, "setArgument:atIndex:", 2, idxConstBoxVA, 3, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, opsArr, "addObject:", 1, invBind, 0, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, opsArr, "addObject:", 1, invMain, 0, 0, 0, NULL, error);
}

/// Appends a static invocation whose argument never moves (`argBoxVA` holds value bytes in SpringBoard).
static BOOL SBAppendConstArgSetter(const RCSpringBoardSessionOps *ops,
                                   uint64_t sigMain,
                                   uint64_t opsArr,
                                   uint64_t target,
                                   const char *selName,
                                   uint64_t argValueAddr,
                                   NSError **error) {
    uint64_t invMain = SBCreateInvSig(ops, sigMain, target, selName, error);
    if (!invMain) return NO;
    return ops->sendMsg(ops->ctx, invMain, "setArgument:atIndex:", 2, argValueAddr, 2, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, opsArr, "addObject:", 1, invMain, 0, 0, 0, NULL, error);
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
    uint64_t invRet = SBCreateInvSig(ops, gSB.sigGetRet, invGet, "getReturnValue:", error);
    if (!invRet) return NO;
    uint64_t outBoxVA = SBBumpAlloc(8);
    if (!outBoxVA) return NO;
    if (!FFProcMemWriteForTarget(&gSB.target, outBoxVA, &outSlotVA, sizeof(outSlotVA))) return NO;
    return ops->sendMsg(ops->ctx, invRet, "setArgument:atIndex:", 2, outBoxVA, 2, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invGet, 0, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, tickOps, "addObject:", 1, invRet, 0, 0, 0, NULL, error);
}

static BOOL SBAppendDynamicCallRet(const RCSpringBoardSessionOps *ops,
                                   uint64_t opsArr,
                                   uint64_t sigCall,
                                   uint64_t templateTarget,
                                   uint64_t targetSlotVA,
                                   const char *selName,
                                   uint64_t arg0SlotVA,
                                   uint64_t outSlotVA,
                                   NSError **error) {
    uint64_t invCall = sigCall
        ? SBCreateInvSig(ops, sigCall, templateTarget, selName, error)
        : SBCreateInv(ops, gSB.invCls, templateTarget, selName, 0, error);
    if (!invCall) return NO;
    if (targetSlotVA != 0) {
        if (!SBAppendSlotArgSetter(ops, gSB.sigSetTarget, opsArr, invCall, "setTarget:",
                                   targetSlotVA, gSB.ctrlVA + kSBCtrlIdx2Const, error)) {
            return NO;
        }
    }
    if (arg0SlotVA != 0) {
        uint64_t invBindArg0 = SBCreateInvSig(ops, gSB.sigSetArg, invCall, "setArgument:atIndex:", error);
        uint64_t argBoxVA = SBBumpAlloc(8);
        if (!invBindArg0 || !argBoxVA) return NO;
        if (!FFProcMemWriteForTarget(&gSB.target, argBoxVA, &arg0SlotVA, sizeof(arg0SlotVA))) return NO;
        if (!ops->sendMsg(ops->ctx, invBindArg0, "setArgument:atIndex:", 2, argBoxVA, 2, 0, 0, NULL, error) ||
            !ops->sendMsg(ops->ctx, invBindArg0, "setArgument:atIndex:", 2, gSB.ctrlVA + kSBCtrlIdx2Const, 3, 0, 0, NULL, error) ||
            !ops->sendMsg(ops->ctx, opsArr, "addObject:", 1, invBindArg0, 0, 0, 0, NULL, error)) {
            return NO;
        }
    }
    if (!ops->sendMsg(ops->ctx, opsArr, "addObject:", 1, invCall, 0, 0, 0, NULL, error)) {
        return NO;
    }
    if (outSlotVA != 0) {
        uint64_t invRet = SBCreateInvSig(ops, gSB.sigGetRet, invCall, "getReturnValue:", error);
        uint64_t outBoxVA = SBBumpAlloc(8);
        if (!invRet || !outBoxVA) return NO;
        if (!FFProcMemWriteForTarget(&gSB.target, outBoxVA, &outSlotVA, sizeof(outSlotVA))) return NO;
        if (!ops->sendMsg(ops->ctx, invRet, "setArgument:atIndex:", 2, outBoxVA, 2, 0, 0, NULL, error) ||
            !ops->sendMsg(ops->ctx, opsArr, "addObject:", 1, invRet, 0, 0, 0, NULL, error)) {
            return NO;
        }
    }
    return YES;
}

/// Appends `[branchTable objectAtIndex:*(uint64_t*)condSlotVA] makeObjectsPerformSelector:@selector(invoke)` to `parentOps`.
static BOOL SBAppendBranchDispatch(const RCSpringBoardSessionOps *ops,
                                   uint64_t parentOps,
                                   uint64_t branchTable,
                                   uint64_t condSlotVA,
                                   uint64_t chosenSlotVA,
                                   uint64_t selInvokeBoxVA,
                                   NSError **error) {
    SB_CHECK(SBAppendDynamicCallRet(ops, parentOps, gSB.sigObjAtIdx,
                                    branchTable, 0, "objectAtIndex:",
                                    condSlotVA, chosenSlotVA, error));
    uint64_t invRun = SBCreateInvSig(ops, gSB.sigMakePerf, branchTable, "makeObjectsPerformSelector:", error);
    SB_CHECK(invRun);
    SB_CHECK(ops->sendMsg(ops->ctx, invRun, "setArgument:atIndex:", 2, selInvokeBoxVA, 2, 0, 0, NULL, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetTarget, parentOps, invRun, "setTarget:",
                                   chosenSlotVA, gSB.ctrlVA + kSBCtrlIdx2Const, error));
    return ops->sendMsg(ops->ctx, parentOps, "addObject:", 1, invRun, 0, 0, 0, NULL, error);
}

/// Creates a dirty-gated `[textLayer setString:[NSString stringWithUTF8String:cstrSlotVA]]`
/// + marks `dirtySlotVA = 1ULL` after execution so static labels cost zero CoreText work at 60Hz.
static BOOL SBAppendDirtyCStringTextUpdater(const RCSpringBoardSessionOps *ops,
                                            uint64_t parentOps,
                                            uint64_t keepAlive,
                                            uint64_t noopOps,
                                            uint64_t textLayer,
                                            uint64_t oneNum,
                                            uint64_t dirtySlotVA,
                                            uint64_t strScratchVA,
                                            uint64_t chosenOpsSlotVA,
                                            uint64_t cstrSlotVA,
                                            uint64_t selInvokeBoxVA,
                                            NSError **error) {
    uint64_t updateOps = 0, tbl = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, gSB.marrCls, "new", 0, 0, 0, 0, 0, &updateOps, error) && updateOps);
    SB_CHECK(ops->sendMsg(ops->ctx, gSB.marrCls, "new", 0, 0, 0, 0, 0, &tbl, error) && tbl);
    SB_CHECK(SBKeep(ops, keepAlive, updateOps, error));
    SB_CHECK(SBKeep(ops, keepAlive, tbl, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tbl, "addObject:", 1, updateOps, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, tbl, "addObject:", 1, noopOps, 0, 0, 0, NULL, error));

    uint64_t cstrPtrBoxVA = SBBumpAlloc(8);
    SB_CHECK(cstrPtrBoxVA && FFProcMemWriteForTarget(&gSB.target, cstrPtrBoxVA, &cstrSlotVA, 8));

    // [NSString stringWithUTF8String:cstrPtr] -> strScratchVA -> [textLayer setString:*strScratchVA]
    uint64_t invStr = SBCreateInvSig(ops, gSB.sigStrUtf8, gSB.strCls, "stringWithUTF8String:", error);
    SB_CHECK(invStr);
    SB_CHECK(ops->sendMsg(ops->ctx, invStr, "setArgument:atIndex:", 2, cstrPtrBoxVA, 2, 0, 0, NULL, error));
    uint64_t invStrRet = SBCreateInvSig(ops, gSB.sigGetRet, invStr, "getReturnValue:", error);
    uint64_t outStrBoxVA = SBBumpAlloc(8);
    SB_CHECK(invStrRet && outStrBoxVA && FFProcMemWriteForTarget(&gSB.target, outStrBoxVA, &strScratchVA, 8));
    SB_CHECK(ops->sendMsg(ops->ctx, invStrRet, "setArgument:atIndex:", 2, outStrBoxVA, 2, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, updateOps, "addObject:", 1, invStr, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, updateOps, "addObject:", 1, invStrRet, 0, 0, 0, NULL, error));

    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetStr, updateOps, textLayer, "setString:",
                                   strScratchVA, gSB.ctrlVA + kSBCtrlIdx2Const, error));
    SB_CHECK(SBAppendDynamicCallRet(ops, updateOps, gSB.sigUllVal, oneNum, 0,
                                    "unsignedLongLongValue", 0, dirtySlotVA, error));

    return SBAppendBranchDispatch(ops, parentOps, tbl, dirtySlotVA, chosenOpsSlotVA, selInvokeBoxVA, error);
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
    dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW);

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
    void *alignCenterSym           = dlsym(RTLD_DEFAULT, "kCAAlignmentCenter");
    uint64_t caAlignCenter         = alignCenterSym ? *(uint64_t *)alignCenterSym : 0;
    void *truncEndSym              = dlsym(RTLD_DEFAULT, "kCATruncationEnd");
    uint64_t caTruncEnd            = truncEndSym ? *(uint64_t *)truncEndSym : 0;

    uint64_t appCls    = ops->nsClass(ops->ctx, "UIApplication", error);
    uint64_t winCls    = ops->nsClass(ops->ctx, "UIWindow", error);
    uint64_t wsCls     = ops->nsClass(ops->ctx, "UIWindowScene", error);
    uint64_t viewCls   = ops->nsClass(ops->ctx, "UIView", error);
    uint64_t tfCls     = ops->nsClass(ops->ctx, "UITextField", error);
    uint64_t lblCls    = ops->nsClass(ops->ctx, "UILabel", error);
    uint64_t layerCls  = ops->nsClass(ops->ctx, "CALayer", error);
    uint64_t textLayerCls = ops->nsClass(ops->ctx, "CATextLayer", error);
    uint64_t caTxCls   = ops->nsClass(ops->ctx, "CATransaction", error);
    uint64_t colorCls  = ops->nsClass(ops->ctx, "UIColor", error);
    uint64_t marrCls   = ops->nsClass(ops->ctx, "NSMutableArray", error);
    uint64_t strCls    = ops->nsClass(ops->ctx, "NSString", error);
    uint64_t numCls    = ops->nsClass(ops->ctx, "NSNumber", error);
    uint64_t invCls    = ops->nsClass(ops->ctx, "NSInvocation", error);
    uint64_t timerCls  = ops->nsClass(ops->ctx, "NSTimer", error);
    uint64_t rlCls     = ops->nsClass(ops->ctx, "NSRunLoop", error);
    SB_CHECK(cfNumberCreateFn && cgColorSpaceCreateFn && cgColorCreateFn &&
             appCls && winCls && viewCls && lblCls && layerCls && textLayerCls &&
             colorCls && marrCls && strCls && numCls && invCls && timerCls && rlCls);

    gSB.invCls = invCls;
    gSB.marrCls = marrCls;
    gSB.strCls = strCls;
    gSB.rpcCount = 0;

    NSMutableDictionary<NSString *, NSNumber *> *numCache = [NSMutableDictionary dictionary];

    // 1. Allocate control & vector geometry arenas in SpringBoard
    SB_PROG(0.42f, @"Đang cấp phát bộ nhớ Vector GPU trên SpringBoard...");
    gSB.ctrlVA = SBAllocRemote(ops, kSBCtrlArenaSize, error);
    gSB.vecVA  = SBAllocRemote(ops, sizeof(SBVectorArenaLayout) + 4096, error);
    SB_CHECK(gSB.ctrlVA && gSB.vecVA);
    if (memsetFn) {
        uint64_t m1[3] = {gSB.ctrlVA, 0, kSBCtrlArenaSize};
        uint64_t m2[3] = {gSB.vecVA, 0, sizeof(SBVectorArenaLayout) + 4096};
        SB_CHECK(ops->callFn(ops->ctx, memsetFn, 3, m1, NULL, error));
        SB_CHECK(ops->callFn(ops->ctx, memsetFn, 3, m2, NULL, error));
    }
    if (mlockFn) {
        uint64_t l1[2] = {gSB.ctrlVA, kSBCtrlArenaSize};
        uint64_t l2[2] = {gSB.vecVA, sizeof(SBVectorArenaLayout) + 4096};
        ops->callFn(ops->ctx, mlockFn, 2, l1, NULL, NULL);
        ops->callFn(ops->ctx, mlockFn, 2, l2, NULL, NULL);
    }
    gSB.bumpCursor = kSBCtrlBumpBase;

    uint64_t cFalse = 0, cTrue = 1, c2 = 2, c3 = 3, c4 = 4;
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlConstFalse8, &cFalse, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlConstTrue8, &cTrue, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIdx2Const, &c2, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIdx3Const, &c3, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIdx4Const, &c4, 8));

    uint64_t keepAlive = 0, tickOps = 0, zeroNum = 0, oneNum = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &keepAlive, error) && keepAlive);
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &tickOps, error) && tickOps);
    SB_CHECK(ops->sendMsg(ops->ctx, keepAlive, "retain", 0, 0, 0, 0, 0, NULL, error));
    SB_CHECK(SBKeep(ops, keepAlive, tickOps, error));
    SB_CHECK(ops->sendMsg(ops->ctx, numCls, "numberWithUnsignedLongLong:", 1, 0, 0, 0, 0, &zeroNum, error) && zeroNum);
    SB_CHECK(ops->sendMsg(ops->ctx, numCls, "numberWithUnsignedLongLong:", 1, 1, 0, 0, 0, &oneNum, error) && oneNum);
    SB_CHECK(SBKeep(ops, keepAlive, zeroNum, error));
    SB_CHECK(SBKeep(ops, keepAlive, oneNum, error));

    SB_LOG(@"[SB] 1/5 Cấp phát bộ nhớ Vector GPU 3x thành công");

    // Cache NSMethodSignatures once to keep RemoteCall fast
    uint64_t protoLayer = 0, protoTextLayer = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &protoLayer, error) && protoLayer);
    SB_CHECK(ops->sendMsg(ops->ctx, textLayerCls, "new", 0, 0, 0, 0, 0, &protoTextLayer, error) && protoTextLayer);
    SB_CHECK(SBKeep(ops, keepAlive, protoLayer, error));
    SB_CHECK(SBKeep(ops, keepAlive, protoTextLayer, error));
    uint64_t protoInv = 0;
    uint64_t selHidden = ops->sel(ops->ctx, "setHidden:");
    uint64_t selBounds = ops->sel(ops->ctx, "setBounds:");
    uint64_t selFrame  = ops->sel(ops->ctx, "setFrame:");
    uint64_t selPos    = ops->sel(ops->ctx, "setPosition:");
    uint64_t selTx     = ops->sel(ops->ctx, "setAffineTransform:");
    uint64_t selBgCol  = ops->sel(ops->ctx, "setBackgroundColor:");
    uint64_t selBdCol  = ops->sel(ops->ctx, "setBorderColor:");
    uint64_t selRad    = ops->sel(ops->ctx, "setCornerRadius:");
    uint64_t selStr    = ops->sel(ops->ctx, "setString:");
    uint64_t selShOff  = ops->sel(ops->ctx, "setShadowOffset:");
    uint64_t selStrUtf = ops->sel(ops->ctx, "stringWithUTF8String:");
    uint64_t selUllVal = ops->sel(ops->ctx, "unsignedLongLongValue");
    uint64_t selObjAt  = ops->sel(ops->ctx, "objectAtIndex:");
    uint64_t selPerf   = ops->sel(ops->ctx, "makeObjectsPerformSelector:");
    uint64_t selSetArg = ops->sel(ops->ctx, "setArgument:atIndex:");
    uint64_t selGetRet = ops->sel(ops->ctx, "getReturnValue:");
    uint64_t selSetTgt = ops->sel(ops->ctx, "setTarget:");
    SB_CHECK(selHidden && selBounds && selFrame && selPos && selTx && selBgCol && selBdCol && selRad && selStr && selShOff);

    SB_CHECK(ops->sendMsg(ops->ctx, protoLayer, "methodSignatureForSelector:", 1, selHidden, 0, 0, 0, &gSB.sigSetHidden, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoLayer, "methodSignatureForSelector:", 1, selBounds, 0, 0, 0, &gSB.sigSetBounds, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoLayer, "methodSignatureForSelector:", 1, selFrame,  0, 0, 0, &gSB.sigSetFrame, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoLayer, "methodSignatureForSelector:", 1, selPos,    0, 0, 0, &gSB.sigSetPos, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoLayer, "methodSignatureForSelector:", 1, selTx,     0, 0, 0, &gSB.sigSetTx, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoLayer, "methodSignatureForSelector:", 1, selBgCol,  0, 0, 0, &gSB.sigSetBgCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoLayer, "methodSignatureForSelector:", 1, selBdCol,  0, 0, 0, &gSB.sigSetBorderCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoLayer, "methodSignatureForSelector:", 1, selRad,    0, 0, 0, &gSB.sigSetRadius, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoTextLayer, "methodSignatureForSelector:", 1, selStr, 0, 0, 0, &gSB.sigSetStr, error));
    SB_CHECK(ops->sendMsg(ops->ctx, strCls, "methodSignatureForSelector:", 1, selStrUtf, 0, 0, 0, &gSB.sigStrUtf8, error));
    SB_CHECK(ops->sendMsg(ops->ctx, oneNum, "methodSignatureForSelector:", 1, selUllVal, 0, 0, 0, &gSB.sigUllVal, error));
    SB_CHECK(ops->sendMsg(ops->ctx, keepAlive, "methodSignatureForSelector:", 1, selObjAt, 0, 0, 0, &gSB.sigObjAtIdx, error));
    SB_CHECK(ops->sendMsg(ops->ctx, keepAlive, "methodSignatureForSelector:", 1, selPerf, 0, 0, 0, &gSB.sigMakePerf, error));

    SB_CHECK(ops->sendMsg(ops->ctx, invCls, "invocationWithMethodSignature:", 1, gSB.sigSetHidden, 0, 0, 0, &protoInv, error) && protoInv);
    SB_CHECK(SBKeep(ops, keepAlive, protoInv, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoInv, "methodSignatureForSelector:", 1, selSetArg, 0, 0, 0, &gSB.sigSetArg, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoInv, "methodSignatureForSelector:", 1, selGetRet, 0, 0, 0, &gSB.sigGetRet, error));
    SB_CHECK(ops->sendMsg(ops->ctx, protoInv, "methodSignatureForSelector:", 1, selSetTgt, 0, 0, 0, &gSB.sigSetTarget, error));
    SB_CHECK(gSB.sigSetHidden && gSB.sigSetFrame && gSB.sigSetPos && gSB.sigSetTx && gSB.sigSetBgCol &&
             gSB.sigSetBorderCol && gSB.sigSetRadius && gSB.sigSetStr && gSB.sigSetArg && gSB.sigGetRet && gSB.sigSetTarget);

    uint64_t sigShadowOffset = 0;
    ops->sendMsg(ops->ctx, protoLayer, "methodSignatureForSelector:", 1, selShOff, 0, 0, 0, &sigShadowOffset, error);
    uint64_t invZeroShadow = sigShadowOffset ? SBCreateInvSig(ops, sigShadowOffset, protoTextLayer, "setShadowOffset:", error) : 0;
    if (invZeroShadow) {
        SB_CHECK(SBKeep(ops, keepAlive, invZeroShadow, error));
        SB_CHECK(ops->sendMsg(ops->ctx, invZeroShadow, "setArgument:atIndex:", 2, gSB.ctrlVA + kSBCtrlZero16B, 2, 0, 0, NULL, error));
    }

    // 2. Active SpringBoard UIWindowScene
    SB_PROG(0.48f, @"Đang lấy ngữ cảnh cửa sổ SpringBoard...");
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
    SB_CHECK(windowScene && SBKeep(ops, keepAlive, windowScene, error));

    // 3. KeyPaths, palette CGColors & crisp fonts
    uint64_t kBW = SBMakeStr(ops, strCls, keepAlive, "bounds.size.width", error);
    uint64_t kBH = SBMakeStr(ops, strCls, keepAlive, "bounds.size.height", error);
    uint64_t kPX = SBMakeStr(ops, strCls, keepAlive, "position.x", error);
    uint64_t kPY = SBMakeStr(ops, strCls, keepAlive, "position.y", error);
    gSB.kCornerRadius  = SBMakeStr(ops, strCls, keepAlive, "cornerRadius", error);
    gSB.kBorderWidth   = SBMakeStr(ops, strCls, keepAlive, "borderWidth", error);
    gSB.kContentsScale = SBMakeStr(ops, strCls, keepAlive, "contentsScale", error);
    gSB.kFontSize      = SBMakeStr(ops, strCls, keepAlive, "fontSize", error);
    gSB.kShadowOpacity = SBMakeStr(ops, strCls, keepAlive, "shadowOpacity", error);
    gSB.kShadowRadius  = SBMakeStr(ops, strCls, keepAlive, "shadowRadius", error);
    SB_CHECK(kBW && kBH && kPX && kPY && gSB.kCornerRadius && gSB.kBorderWidth &&
             gSB.kContentsScale && gSB.kFontSize && gSB.kShadowOpacity && gSB.kShadowRadius);

    uint64_t cgSpace = 0;
    SB_CHECK(ops->callFn(ops->ctx, cgColorSpaceCreateFn, 0, NULL, &cgSpace, error) && cgSpace);

    uint64_t cgClear = 0, cgBlack = 0, cgWhite = 0, cgCrimson = 0, cgIceCyan = 0;
    uint64_t cgRedBright = 0, cgHpTrack = 0, cgHpGreen = 0, cgHpOrange = 0, cgHpYellow = 0, cgHpRed = 0;
    uint64_t cgTestBg = 0, cgGreenBorder = 0;
    uint64_t clearCol = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.00, 0.00, 0.00, 0.00, keepAlive, &cgClear, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.00, 0.00, 0.00, 0.94, keepAlive, &cgBlack, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 1.00, 1.00, 1.00, keepAlive, &cgWhite, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 0.16, 0.22, 1.00, keepAlive, &cgCrimson, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.74, 0.93, 1.00, 1.00, keepAlive, &cgIceCyan, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 0.22, 0.28, 1.00, keepAlive, &cgRedBright, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.04, 0.05, 0.08, 0.95, keepAlive, &cgHpTrack, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.13, 0.90, 0.41, 1.00, keepAlive, &cgHpGreen, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 0.55, 0.10, 1.00, keepAlive, &cgHpOrange, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 0.88, 0.20, 1.00, keepAlive, &cgHpYellow, error);
    SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 1.00, 0.18, 0.26, 1.00, keepAlive, &cgHpRed, error);
    uint64_t testBgCol = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.04, 0.14, 0.10, 0.85, keepAlive, &cgTestBg, error);
    uint64_t greenCol  = SBMakeColorRGBA(ops, colorCls, cgSpace, cgColorCreateFn, cgColorReleaseFn, 0.18, 0.96, 0.52, 0.95, keepAlive, &cgGreenBorder, error);
    if (cgColorSpaceReleaseFn) {
        ops->callFn(ops->ctx, cgColorSpaceReleaseFn, 1, &cgSpace, NULL, error);
    }
    SB_CHECK(clearCol && cgBlack && cgWhite && cgCrimson && cgIceCyan && cgRedBright &&
             cgHpTrack && cgHpGreen && cgHpOrange && cgHpYellow && cgHpRed);
    gSB.cgColBlack     = cgBlack;
    gSB.cgColWhite     = cgWhite;
    gSB.cgColRedBright = cgRedBright;
    gSB.cgColHpGreen   = cgHpGreen;
    gSB.cgColHpOrange  = cgHpOrange;
    gSB.cgColHpYellow  = cgHpYellow;
    gSB.cgColHpRed     = cgHpRed;

    if (!caAlignCenter) caAlignCenter = SBMakeStr(ops, strCls, keepAlive, "center", error);
    if (!caTruncEnd)    caTruncEnd    = SBMakeStr(ops, strCls, keepAlive, "end", error);

    uint64_t fontHeader = SBMakeCTFont(ops, strCls, ctFontCreateFn, difftimeFn, keepAlive, "HelveticaNeue-Bold", 21, error);
    uint64_t fontName   = SBMakeCTFont(ops, strCls, ctFontCreateFn, difftimeFn, keepAlive, "HelveticaNeue-Bold", 11, error);
    uint64_t fontDist   = SBMakeCTFont(ops, strCls, ctFontCreateFn, difftimeFn, keepAlive, "HelveticaNeue-Medium", 10, error);
    uint64_t fontTest   = SBMakeCTFont(ops, strCls, ctFontCreateFn, difftimeFn, keepAlive, "HelveticaNeue-Medium", 12, error);

    CGFloat portW = gSB.portraitBounds.width;
    CGFloat portH = gSB.portraitBounds.height;
    double  scale = (gSB.screenScale >= 1.0) ? (double)gSB.screenScale : 3.0;

    // 4. Touch-passthrough overlay window + secure-capture container
    uint64_t overlayWin = 0, testBanner = 0, testLbl = 0;
    uint64_t allowsHitSel = ops->sel(ops->ctx, "setAllowsHitTesting:");

    SB_CHECK(ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &overlayWin, error) && overlayWin);
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &overlayWin, error) && overlayWin);
    SB_CHECK(SBKeep(ops, keepAlive, overlayWin, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setClipsToBounds:", 1, 0, 0, 0, 0, NULL, error));
    ops->sendMsg(ops->ctx, overlayWin, "setAutoresizingMask:", 1, 0, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetWindowLevel(ops, overlayWin, difftimeFn, 1000000, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, overlayWin, YES, cfNumberCreateFn, keepAlive, numCache, kBW, kBH, kPX, kPY,
                                    portW * 0.5, portH * 0.5, portW, portH, error));

    uint64_t secField = 0, secCanvas = 0, secContainer = overlayWin;
    BOOL initHideCapture = initialSettings.hideFromCapture;
    if (tfCls && ops->sendMsg(ops->ctx, tfCls, "new", 0, 0, 0, 0, 0, &secField, error) && secField) {
        SB_CHECK(SBKeep(ops, keepAlive, secField, error));
        ops->sendMsg(ops->ctx, secField, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, secField, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, secField, "setEnabled:", 1, 0, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, secField, "setClipsToBounds:", 1, 0, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, secField, "setAutoresizingMask:", 1, 18, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, secField, "setContentVerticalAlignment:", 1, 3, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, secField, "setSecureTextEntry:", 1, 1, 0, 0, 0, NULL, error);
        SBSetLayerBoundsAndPos(ops, secField, YES, cfNumberCreateFn, keepAlive, numCache, kBW, kBH, kPX, kPY,
                               portW * 0.5, portH * 0.5, portW, portH, NULL);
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
            SBSetLayerBoundsAndPos(ops, secCanvas, YES, cfNumberCreateFn, keepAlive, numCache, kBW, kBH, kPX, kPY,
                                   portW * 0.5, portH * 0.5, portW, portH, NULL);
            secContainer = secCanvas;
        }
        if (!initHideCapture) {
            ops->sendMsg(ops->ctx, secField, "setSecureTextEntry:", 1, 0, 0, 0, 0, NULL, error);
        }
    }

    // Diagnostic native UIView banner
    SB_CHECK(ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &testBanner, error) && testBanner);
    SB_CHECK(SBKeep(ops, keepAlive, testBanner, error));
    ops->sendMsg(ops->ctx, testBanner, "setBackgroundColor:", 1, testBgCol ?: clearCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, testBanner, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, testBanner, YES, cfNumberCreateFn, keepAlive, numCache, kBW, kBH, kPX, kPY,
                           portW * 0.5, 160.0, 214.0, 26.0, NULL);
    {
        uint64_t tbLayer = 0;
        if (ops->sendMsg(ops->ctx, testBanner, "layer", 0, 0, 0, 0, 0, &tbLayer, error) && tbLayer) {
            SBSetLayerKVCNum(ops, tbLayer, cfNumberCreateFn, keepAlive, numCache, gSB.kCornerRadius, 8.0, NULL);
            SBSetLayerKVCNum(ops, tbLayer, cfNumberCreateFn, keepAlive, numCache, gSB.kBorderWidth, 1.5, NULL);
            if (cgGreenBorder) ops->sendMsg(ops->ctx, tbLayer, "setBorderColor:", 1, cgGreenBorder, 0, 0, 0, NULL, error);
        }
    }
    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &testLbl, error) && testLbl);
    SB_CHECK(SBKeep(ops, keepAlive, testLbl, error));
    ops->sendMsg(ops->ctx, testLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, "DIRECT OVERLAY OK", error), 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, testLbl, "setTextColor:", 1, greenCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, testLbl, "setTextAlignment:", 1, 1, 0, 0, 0, NULL, error);
    if (fontTest) ops->sendMsg(ops->ctx, testLbl, "setFont:", 1, fontTest, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, testLbl, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
    SBSetLayerBoundsAndPos(ops, testLbl, YES, cfNumberCreateFn, keepAlive, numCache, kBW, kBH, kPX, kPY,
                           107.0, 13.0, 204.0, 20.0, NULL);
    ops->sendMsg(ops->ctx, testBanner, "addSubview:", 1, testLbl, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, secContainer, "addSubview:", 1, testBanner, 0, 0, 0, NULL, error);

    uint64_t secLayer = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, secContainer, "layer", 0, 0, 0, 0, 0, &secLayer, error) && secLayer);

    if (allowsHitSel) {
        uint64_t vlist[4] = {overlayWin, secField, secCanvas, testBanner};
        for (int vi = 0; vi < 4; ++vi) {
            if (!vlist[vi]) continue;
            uint64_t ly = 0, hasAllows = 0;
            if (ops->sendMsg(ops->ctx, vlist[vi], "layer", 0, 0, 0, 0, 0, &ly, error) && ly &&
                ops->sendMsg(ops->ctx, ly, "respondsToSelector:", 1, allowsHitSel, 0, 0, 0, &hasAllows, error) &&
                (hasAllows & 0xff)) {
                ops->sendMsg(ops->ctx, ly, "setAllowsHitTesting:", 1, 0, 0, 0, 0, NULL, error);
            }
        }
    }

    // 5. Build Native Retina GPU Vector Layer Hierarchy inside secContainer.layer
    SB_PROG(0.60f, @"Đang dựng lớp Vector GPU Retina 3x trên SpringBoard...");
    uint64_t espRootLayer = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &espRootLayer, error) && espRootLayer);
    SB_CHECK(SBKeep(ops, keepAlive, espRootLayer, error));
    ops->sendMsg(ops->ctx, espRootLayer, "setMasksToBounds:", 1, 0, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, espRootLayer, "setHidden:", 1, 1, 0, 0, 0, NULL, error);
    if (allowsHitSel) ops->sendMsg(ops->ctx, espRootLayer, "setAllowsHitTesting:", 1, 0, 0, 0, 0, NULL, error);
    SBSetLayerKVCNum(ops, espRootLayer, cfNumberCreateFn, keepAlive, numCache, gSB.kContentsScale, scale, NULL);
    SBSetLayerBoundsAndPos(ops, espRootLayer, NO, cfNumberCreateFn, keepAlive, numCache, kBW, kBH, kPX, kPY,
                           portW * 0.5, portH * 0.5, portW, portH, NULL);
    SB_CHECK(ops->sendMsg(ops->ctx, secLayer, "addSublayer:", 1, espRootLayer, 0, 0, 0, NULL, error));

    gSB.overlayWinVA = overlayWin;
    gSB.secFieldVA = secField;
    gSB.testBannerVA = testBanner;
    gSB.espRootLayerVA = espRootLayer;
    gSB.hideCapture = initHideCapture;

    if (ops->phasePause) SB_CHECK(ops->phasePause(ops->ctx, @"astra-phase-1", error));

    // Create 6 group layers (Z-order: tracers -> skel -> boxes -> hp -> names -> dists)
    uint64_t tracersGroup = 0, skelGroup = 0, boxesGroup = 0, hpGroup = 0, namesGroup = 0, distsGroup = 0;
    uint64_t *grpTargets[6] = {&tracersGroup, &skelGroup, &boxesGroup, &hpGroup, &namesGroup, &distsGroup};
    for (int gi = 0; gi < 6; ++gi) {
        uint64_t g = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &g, error) && g);
        SB_CHECK(SBKeep(ops, keepAlive, g, error));
        ops->sendMsg(ops->ctx, g, "setMasksToBounds:", 1, 0, 0, 0, 0, NULL, error);
        if (allowsHitSel) ops->sendMsg(ops->ctx, g, "setAllowsHitTesting:", 1, 0, 0, 0, 0, NULL, error);
        SB_CHECK(ops->sendMsg(ops->ctx, espRootLayer, "addSublayer:", 1, g, 0, 0, 0, NULL, error));
        *grpTargets[gi] = g;
    }

    // FOV Outer + Inner + Header
    uint64_t fovOuter = 0, fovInner = 0, headerLayer = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &fovOuter, error) && fovOuter);
    SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &fovInner, error) && fovInner);
    SB_CHECK(SBKeep(ops, keepAlive, fovOuter, error) && SBKeep(ops, keepAlive, fovInner, error));
    ops->sendMsg(ops->ctx, fovOuter, "setBorderColor:", 1, cgBlack, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovInner, "setBorderColor:", 1, cgWhite, 0, 0, 0, NULL, error);
    SBSetLayerKVCNum(ops, fovOuter, cfNumberCreateFn, keepAlive, numCache, gSB.kBorderWidth, 2.1, NULL);
    SBSetLayerKVCNum(ops, fovInner, cfNumberCreateFn, keepAlive, numCache, gSB.kBorderWidth, 1.1, NULL);
    SBSetLayerKVCNum(ops, fovOuter, cfNumberCreateFn, keepAlive, numCache, gSB.kContentsScale, scale, NULL);
    SBSetLayerKVCNum(ops, fovInner, cfNumberCreateFn, keepAlive, numCache, gSB.kContentsScale, scale, NULL);
    ops->sendMsg(ops->ctx, fovOuter, "setAllowsEdgeAntialiasing:", 1, 1, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovInner, "setAllowsEdgeAntialiasing:", 1, 1, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovOuter, "setHidden:", 1, 1, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovInner, "setHidden:", 1, 1, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, espRootLayer, "addSublayer:", 1, fovOuter, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, espRootLayer, "addSublayer:", 1, fovInner, 0, 0, 0, NULL, error));

    SB_CHECK(ops->sendMsg(ops->ctx, textLayerCls, "new", 0, 0, 0, 0, 0, &headerLayer, error) && headerLayer);
    SB_CHECK(SBKeep(ops, keepAlive, headerLayer, error));
    if (fontHeader) ops->sendMsg(ops->ctx, headerLayer, "setFont:", 1, fontHeader, 0, 0, 0, NULL, error);
    SBSetLayerKVCNum(ops, headerLayer, cfNumberCreateFn, keepAlive, numCache, gSB.kFontSize, 21.0, NULL);
    SBSetLayerKVCNum(ops, headerLayer, cfNumberCreateFn, keepAlive, numCache, gSB.kContentsScale, scale, NULL);
    ops->sendMsg(ops->ctx, headerLayer, "setForegroundColor:", 1, cgCrimson, 0, 0, 0, NULL, error);
    if (caAlignCenter) ops->sendMsg(ops->ctx, headerLayer, "setAlignmentMode:", 1, caAlignCenter, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, headerLayer, "setWrapped:", 1, 0, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, headerLayer, "setMasksToBounds:", 1, 0, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, headerLayer, "setShadowColor:", 1, cgBlack, 0, 0, 0, NULL, error);
    SBSetLayerKVCNum(ops, headerLayer, cfNumberCreateFn, keepAlive, numCache, gSB.kShadowOpacity, 1.0, NULL);
    SBSetLayerKVCNum(ops, headerLayer, cfNumberCreateFn, keepAlive, numCache, gSB.kShadowRadius, 0.55, NULL);
    if (invZeroShadow) {
        ops->sendMsg(ops->ctx, invZeroShadow, "setTarget:", 1, headerLayer, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, invZeroShadow, "invoke", 0, 0, 0, 0, 0, NULL, error);
    }
    SBSetLayerBoundsAndPos(ops, headerLayer, NO, cfNumberCreateFn, keepAlive, numCache, kBW, kBH, kPX, kPY,
                           portH * 0.5, 44.0, 240.0, 28.0, NULL);
    ops->sendMsg(ops->ctx, headerLayer, "setHidden:", 1, 1, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, espRootLayer, "addSublayer:", 1, headerLayer, 0, 0, 0, NULL, error));

    SB_LOG(@"[SB] 2/3 Đã dựng FOV & Vector Canvas Retina %.0fx (xuyên chạm)", scale);

    // 6. Initialize shared control slots
    uint8_t bTrue = 1, bFalse = 0, bHideCap = initHideCapture ? 1 : 0;
    uint64_t initPubSeq = 1, initAckSeq = 0, zeroSeq = 0;
    gSB.pubSeq = 1;
    gSB.hidePubSeq = 0;
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlPubSeq, &initPubSeq, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlAckSeq, &initAckSeq, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &bFalse, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &bTrue, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlHideCapture, &bHideCap, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlHidePubSeq, &zeroSeq, 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlHideAckSeq, &zeroSeq, 8));

    memset(&gVecShadow, 0, sizeof(gVecShadow));
    gVecShadow.canvasBounds = CGRectMake(0.0, 0.0, portW, portH);
    gVecShadow.canvasTx = CGAffineTransformIdentity;
    gVecShadow.espRootHidden = 1;
    gVecShadow.fovHidden = 1;
    gVecShadow.fovOuterFrame = CGRectMake(0.0, 0.0, 220.0, 220.0);
    gVecShadow.fovOuterCornerRadius = 110.0;
    gVecShadow.fovFrame = CGRectMake(0.0, 0.0, 220.0, 220.0);
    gVecShadow.fovCornerRadius = 110.0;
    gVecShadow.fovBorderCGCol = cgWhite;
    gVecShadow.headerHidden = 1;
    gVecShadow.headerDirtyIdx = 1;
    gVecShadow.headerPos = CGPointMake(portH * 0.5, 44.0);
    gVecShadow.skelGroupSkipIdx = 1;
    for (int c = 0; c < 5; ++c) {
        gVecShadow.skelChunkSkipIdx[c] = 1;
    }
    for (int i = 0; i < HUD_MAX_ESP_ENEMIES; ++i) {
        gVecShadow.enemies[i].skipSlotIdx = 1;
        gVecShadow.enemies[i].boxHidden = 1;
        gVecShadow.enemies[i].tracerHidden = 1;
        gVecShadow.enemies[i].nameDirtyIdx = 1;
        gVecShadow.enemies[i].distDirtyIdx = 1;
        gVecShadow.enemies[i].hpFillCGCol = cgHpGreen;
        gVecShadow.enemies[i].tracerBounds = CGRectMake(0.0, 0.0, 1.0, 2.3);
        gVecShadow.enemies[i].tracerTx = CGAffineTransformIdentity;
    }
    for (int k = 0; k < HUD_MAX_SKEL_SEGS; ++k) {
        gVecShadow.skel[k].hidden = 1;
        gVecShadow.skel[k].bgCGCol = cgWhite;
        gVecShadow.skel[k].bounds = CGRectMake(0.0, 0.0, 1.0, 2.4);
        gVecShadow.skel[k].tx = CGAffineTransformIdentity;
    }
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.vecVA, &gVecShadow, sizeof(gVecShadow)));
    gVecShadowValid = YES;

    // Allocate enemy layer pools (12 slots)
    SB_PROG(0.70f, @"Đang tạo GPU layer pool ESP (Box/HP/Name/Line)...");
    uint64_t boxOuterL[HUD_MAX_ESP_ENEMIES] = {0};
    uint64_t boxInnerL[HUD_MAX_ESP_ENEMIES] = {0};
    uint64_t hpTrackL[HUD_MAX_ESP_ENEMIES]  = {0};
    uint64_t hpFillL[HUD_MAX_ESP_ENEMIES]   = {0};
    uint64_t nameL[HUD_MAX_ESP_ENEMIES]     = {0};
    uint64_t distL[HUD_MAX_ESP_ENEMIES]     = {0};
    uint64_t tracerL[HUD_MAX_ESP_ENEMIES]   = {0};

    for (int i = 0; i < HUD_MAX_ESP_ENEMIES; ++i) {
        SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &boxOuterL[i], error) && boxOuterL[i]);
        SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &boxInnerL[i], error) && boxInnerL[i]);
        SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &hpTrackL[i],  error) && hpTrackL[i]);
        SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &hpFillL[i],   error) && hpFillL[i]);
        SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &tracerL[i],   error) && tracerL[i]);
        SB_CHECK(ops->sendMsg(ops->ctx, textLayerCls, "new", 0, 0, 0, 0, 0, &nameL[i], error) && nameL[i]);
        SB_CHECK(ops->sendMsg(ops->ctx, textLayerCls, "new", 0, 0, 0, 0, 0, &distL[i], error) && distL[i]);
        SB_CHECK(SBKeep(ops, keepAlive, boxOuterL[i], error) && SBKeep(ops, keepAlive, boxInnerL[i], error) &&
                 SBKeep(ops, keepAlive, hpTrackL[i],  error) && SBKeep(ops, keepAlive, hpFillL[i],   error) &&
                 SBKeep(ops, keepAlive, tracerL[i],   error) && SBKeep(ops, keepAlive, nameL[i], error) &&
                 SBKeep(ops, keepAlive, distL[i], error));

        // Box outer (black) + inner (white)
        ops->sendMsg(ops->ctx, boxOuterL[i], "setBorderColor:", 1, cgBlack, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, boxInnerL[i], "setBorderColor:", 1, cgWhite, 0, 0, 0, NULL, error);
        SBSetLayerKVCNum(ops, boxOuterL[i], cfNumberCreateFn, keepAlive, numCache, gSB.kBorderWidth, 1.85, NULL);
        SBSetLayerKVCNum(ops, boxInnerL[i], cfNumberCreateFn, keepAlive, numCache, gSB.kBorderWidth, 0.95, NULL);
        SBSetLayerKVCNum(ops, boxOuterL[i], cfNumberCreateFn, keepAlive, numCache, gSB.kContentsScale, scale, NULL);
        SBSetLayerKVCNum(ops, boxInnerL[i], cfNumberCreateFn, keepAlive, numCache, gSB.kContentsScale, scale, NULL);
        ops->sendMsg(ops->ctx, boxOuterL[i], "setHidden:", 1, 1, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, boxInnerL[i], "setHidden:", 1, 1, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, boxesGroup, "addSublayer:", 1, boxOuterL[i], 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, boxesGroup, "addSublayer:", 1, boxInnerL[i], 0, 0, 0, NULL, error);

        // HP Track + Fill
        ops->sendMsg(ops->ctx, hpTrackL[i], "setBackgroundColor:", 1, cgHpTrack, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, hpTrackL[i], "setBorderColor:", 1, cgBlack, 0, 0, 0, NULL, error);
        SBSetLayerKVCNum(ops, hpTrackL[i], cfNumberCreateFn, keepAlive, numCache, gSB.kBorderWidth, 0.65, NULL);
        ops->sendMsg(ops->ctx, hpFillL[i],  "setBackgroundColor:", 1, cgHpGreen, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, hpTrackL[i], "setHidden:", 1, 1, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, hpFillL[i],  "setHidden:", 1, 1, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, hpGroup, "addSublayer:", 1, hpTrackL[i], 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, hpGroup, "addSublayer:", 1, hpFillL[i], 0, 0, 0, NULL, error);

        // Name & Distance 3x Retina CATextLayer
        for (int ti = 0; ti < 2; ++ti) {
            uint64_t tly = (ti == 0) ? nameL[i] : distL[i];
            if (ti == 0 && fontName) ops->sendMsg(ops->ctx, tly, "setFont:", 1, fontName, 0, 0, 0, NULL, error);
            if (ti == 1 && fontDist) ops->sendMsg(ops->ctx, tly, "setFont:", 1, fontDist, 0, 0, 0, NULL, error);
            SBSetLayerKVCNum(ops, tly, cfNumberCreateFn, keepAlive, numCache, gSB.kFontSize, (ti == 0) ? 11.0 : 10.0, NULL);
            SBSetLayerKVCNum(ops, tly, cfNumberCreateFn, keepAlive, numCache, gSB.kContentsScale, scale, NULL);
            ops->sendMsg(ops->ctx, tly, "setForegroundColor:", 1, (ti == 0) ? cgWhite : cgIceCyan, 0, 0, 0, NULL, error);
            if (caAlignCenter) ops->sendMsg(ops->ctx, tly, "setAlignmentMode:", 1, caAlignCenter, 0, 0, 0, NULL, error);
            if (caTruncEnd)    ops->sendMsg(ops->ctx, tly, "setTruncationMode:", 1, caTruncEnd, 0, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, tly, "setWrapped:", 1, 0, 0, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, tly, "setMasksToBounds:", 1, 0, 0, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, tly, "setShadowColor:", 1, cgBlack, 0, 0, 0, NULL, error);
            SBSetLayerKVCNum(ops, tly, cfNumberCreateFn, keepAlive, numCache, gSB.kShadowOpacity, 1.0, NULL);
            SBSetLayerKVCNum(ops, tly, cfNumberCreateFn, keepAlive, numCache, gSB.kShadowRadius, 0.45, NULL);
            if (invZeroShadow) {
                ops->sendMsg(ops->ctx, invZeroShadow, "setTarget:", 1, tly, 0, 0, 0, NULL, error);
                ops->sendMsg(ops->ctx, invZeroShadow, "invoke", 0, 0, 0, 0, 0, NULL, error);
            }
            SBSetLayerBoundsAndPos(ops, tly, NO, cfNumberCreateFn, keepAlive, numCache, kBW, kBH, kPX, kPY,
                                   0.0, 0.0, (ti == 0) ? 156.0 : 88.0, (ti == 0) ? 16.0 : 14.0, NULL);
            ops->sendMsg(ops->ctx, tly, "setHidden:", 1, 1, 0, 0, 0, NULL, error);
        }
        ops->sendMsg(ops->ctx, namesGroup, "addSublayer:", 1, nameL[i], 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, distsGroup, "addSublayer:", 1, distL[i], 0, 0, 0, NULL, error);

        // Tracer line CALayer
        ops->sendMsg(ops->ctx, tracerL[i], "setBackgroundColor:", 1, cgWhite, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, tracerL[i], "setBorderColor:", 1, cgBlack, 0, 0, 0, NULL, error);
        SBSetLayerKVCNum(ops, tracerL[i], cfNumberCreateFn, keepAlive, numCache, gSB.kBorderWidth, 0.65, NULL);
        SBSetLayerKVCNum(ops, tracerL[i], cfNumberCreateFn, keepAlive, numCache, gSB.kCornerRadius, 1.15, NULL);
        SBSetLayerKVCNum(ops, tracerL[i], cfNumberCreateFn, keepAlive, numCache, gSB.kContentsScale, scale, NULL);
        ops->sendMsg(ops->ctx, tracerL[i], "setAllowsEdgeAntialiasing:", 1, 1, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, tracerL[i], "setHidden:", 1, 1, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, tracersGroup, "addSublayer:", 1, tracerL[i], 0, 0, 0, NULL, error);

        if (ops->phasePause && (i % 3) == 2) {
            SB_CHECK(ops->phasePause(ops->ctx, @"astra-enemy-pool", error));
        }
    }

    // Allocate skeleton segment pool (60 segments)
    SB_PROG(0.78f, @"Đang tạo GPU Skeleton Pool 60 đoạn xương...");
    uint64_t skelL[HUD_MAX_SKEL_SEGS] = {0};
    for (int k = 0; k < HUD_MAX_SKEL_SEGS; ++k) {
        SB_CHECK(ops->sendMsg(ops->ctx, layerCls, "new", 0, 0, 0, 0, 0, &skelL[k], error) && skelL[k]);
        SB_CHECK(SBKeep(ops, keepAlive, skelL[k], error));
        ops->sendMsg(ops->ctx, skelL[k], "setBackgroundColor:", 1, cgWhite, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, skelL[k], "setBorderColor:", 1, cgBlack, 0, 0, 0, NULL, error);
        SBSetLayerKVCNum(ops, skelL[k], cfNumberCreateFn, keepAlive, numCache, gSB.kBorderWidth, 0.65, NULL);
        SBSetLayerKVCNum(ops, skelL[k], cfNumberCreateFn, keepAlive, numCache, gSB.kCornerRadius, 1.20, NULL);
        SBSetLayerKVCNum(ops, skelL[k], cfNumberCreateFn, keepAlive, numCache, gSB.kContentsScale, scale, NULL);
        ops->sendMsg(ops->ctx, skelL[k], "setAllowsEdgeAntialiasing:", 1, 1, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, skelL[k], "setHidden:", 1, 1, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, skelGroup, "addSublayer:", 1, skelL[k], 0, 0, 0, NULL, error);
        if (ops->phasePause && (k % 15) == 14) {
            SB_CHECK(ops->phasePause(ops->ctx, @"astra-skel-pool", error));
        }
    }

    // 7. Build Sequence-Gated GPU Layer Update Pipeline (`tickOps` -> `frameOps`)
    SB_PROG(0.86f, @"Đang biên dịch chuỗi cập nhật GPU 60Hz (CATransaction)...");
    uint64_t frameOps = 0, noopOps = 0, branchTable = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &frameOps, error) && frameOps);
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &noopOps, error) && noopOps);
    SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &branchTable, error) && branchTable);
    SB_CHECK(SBKeep(ops, keepAlive, frameOps, error) && SBKeep(ops, keepAlive, noopOps, error) && SBKeep(ops, keepAlive, branchTable, error));
    SB_CHECK(ops->sendMsg(ops->ctx, branchTable, "addObject:", 1, frameOps, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, branchTable, "addObject:", 1, noopOps, 0, 0, 0, NULL, error));

    uint64_t tickInvokeSel = ops->sel(ops->ctx, "invoke");
    uint64_t selBoxVA = SBBumpAlloc(8);
    SB_CHECK(tickInvokeSel && selBoxVA && FFProcMemWriteForTarget(&gSB.target, selBoxVA, &tickInvokeSel, 8));

    // Ack seq update FIRST inside frameOps
    SB_CHECK(SBAppendDynamicCallRet(ops, frameOps, gSB.sigUllVal, zeroNum, gSB.ctrlVA + kSBCtrlScratchPubNum,
                                    "unsignedLongLongValue", 0, gSB.ctrlVA + kSBCtrlAckSeq, error));

    // Wrap ALL layer geometry updates inside [CATransaction begin]; [CATransaction setDisableActions:YES]; ... [CATransaction commit]
    // so CoreAnimation NEVER inserts implicit 0.25s trailing animations!
    if (caTxCls) {
        uint64_t invBegin = SBCreateInv(ops, invCls, caTxCls, "begin", 0, error);
        uint64_t invDis   = SBCreateInv(ops, invCls, caTxCls, "setDisableActions:", 0, error);
        if (invBegin) ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invBegin, 0, 0, 0, NULL, error);
        if (invDis) {
            ops->sendMsg(ops->ctx, invDis, "setArgument:atIndex:", 2, gSB.ctrlVA + kSBCtrlConstTrue8, 2, 0, 0, NULL, error);
            ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invDis, 0, 0, 0, NULL, error);
        }
    }

    uint64_t v = gSB.vecVA;
    uint64_t idx2 = gSB.ctrlVA + kSBCtrlIdx2Const;

    // Window & Banner visibility + ESP Canvas bounds/orientation/visibility
    uint64_t sigWinHide = 0;
    ops->sendMsg(ops->ctx, overlayWin, "methodSignatureForSelector:", 1, selHidden, 0, 0, 0, &sigWinHide, error);
    SB_CHECK(SBAppendSlotArgSetter(ops, sigWinHide ?: gSB.sigSetHidden, frameOps, overlayWin, "setHidden:", gSB.ctrlVA + kSBCtrlOverlayHidden, idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, sigWinHide ?: gSB.sigSetHidden, frameOps, testBanner, "setHidden:", gSB.ctrlVA + kSBCtrlTestHidden, idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, frameOps, espRootLayer, "setHidden:", v + offsetof(SBVectorArenaLayout, espRootHidden), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetBounds, frameOps, espRootLayer, "setBounds:", v + offsetof(SBVectorArenaLayout, canvasBounds), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetTx, frameOps, espRootLayer, "setAffineTransform:", v + offsetof(SBVectorArenaLayout, canvasTx), idx2, error));

    // Group container visibility toggles
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, frameOps, boxesGroup,   "setHidden:", v + offsetof(SBVectorArenaLayout, boxesGroupHidden), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, frameOps, hpGroup,      "setHidden:", v + offsetof(SBVectorArenaLayout, hpGroupHidden), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, frameOps, namesGroup,   "setHidden:", v + offsetof(SBVectorArenaLayout, namesGroupHidden), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, frameOps, distsGroup,   "setHidden:", v + offsetof(SBVectorArenaLayout, distsGroupHidden), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, frameOps, tracersGroup, "setHidden:", v + offsetof(SBVectorArenaLayout, tracersGroupHidden), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, frameOps, skelGroup,    "setHidden:", v + offsetof(SBVectorArenaLayout, skelGroupHidden), idx2, error));

    // FOV Circle
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden,    frameOps, fovOuter, "setHidden:",       v + offsetof(SBVectorArenaLayout, fovHidden), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetFrame,     frameOps, fovOuter, "setFrame:",        v + offsetof(SBVectorArenaLayout, fovOuterFrame), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetRadius,    frameOps, fovOuter, "setCornerRadius:", v + offsetof(SBVectorArenaLayout, fovOuterCornerRadius), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden,    frameOps, fovInner, "setHidden:",       v + offsetof(SBVectorArenaLayout, fovHidden), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetFrame,     frameOps, fovInner, "setFrame:",        v + offsetof(SBVectorArenaLayout, fovFrame), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetRadius,    frameOps, fovInner, "setCornerRadius:", v + offsetof(SBVectorArenaLayout, fovCornerRadius), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetBorderCol, frameOps, fovInner, "setBorderColor:",  v + offsetof(SBVectorArenaLayout, fovBorderCGCol), idx2, error));

    // Header "Enemies: N"
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, frameOps, headerLayer, "setHidden:",   v + offsetof(SBVectorArenaLayout, headerHidden), idx2, error));
    SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetPos,    frameOps, headerLayer, "setPosition:", v + offsetof(SBVectorArenaLayout, headerPos), idx2, error));
    SB_CHECK(SBAppendDirtyCStringTextUpdater(ops, frameOps, keepAlive, noopOps, headerLayer, oneNum,
                                             v + offsetof(SBVectorArenaLayout, headerDirtyIdx),
                                             v + offsetof(SBVectorArenaLayout, headerStrScratch),
                                             v + offsetof(SBVectorArenaLayout, headerChosenOps),
                                             v + offsetof(SBVectorArenaLayout, headerCStr),
                                             selBoxVA, error));

    // Enemy slots 0..HUD_MAX_ESP_ENEMIES-1 (branched: active -> update all; unused -> setHidden:YES only!)
    for (int i = 0; i < HUD_MAX_ESP_ENEMIES; ++i) {
        uint64_t es = v + offsetof(SBVectorArenaLayout, enemies) + (uint64_t)i * sizeof(gVecShadow.enemies[0]);
        uint64_t showOps = 0, hideOps = 0, sTbl = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &showOps, error) && showOps);
        SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &hideOps, error) && hideOps);
        SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &sTbl, error) && sTbl);
        SB_CHECK(SBKeep(ops, keepAlive, showOps, error) && SBKeep(ops, keepAlive, hideOps, error) && SBKeep(ops, keepAlive, sTbl, error));
        SB_CHECK(ops->sendMsg(ops->ctx, sTbl, "addObject:", 1, showOps, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, sTbl, "addObject:", 1, hideOps, 0, 0, 0, NULL, error));

        uint64_t bHide = es + offsetof(__typeof__(gVecShadow.enemies[0]), boxHidden);
        uint64_t tHide = es + offsetof(__typeof__(gVecShadow.enemies[0]), tracerHidden);
        uint64_t cTrue = gSB.ctrlVA + kSBCtrlConstTrue8;

        // hideOps[i]: hide all 7 layers for slot i
        SB_CHECK(SBAppendConstArgSetter(ops, gSB.sigSetHidden, hideOps, boxOuterL[i], "setHidden:", cTrue, error));
        SB_CHECK(SBAppendConstArgSetter(ops, gSB.sigSetHidden, hideOps, boxInnerL[i], "setHidden:", cTrue, error));
        SB_CHECK(SBAppendConstArgSetter(ops, gSB.sigSetHidden, hideOps, hpTrackL[i],  "setHidden:", cTrue, error));
        SB_CHECK(SBAppendConstArgSetter(ops, gSB.sigSetHidden, hideOps, hpFillL[i],   "setHidden:", cTrue, error));
        SB_CHECK(SBAppendConstArgSetter(ops, gSB.sigSetHidden, hideOps, nameL[i],     "setHidden:", cTrue, error));
        SB_CHECK(SBAppendConstArgSetter(ops, gSB.sigSetHidden, hideOps, distL[i],     "setHidden:", cTrue, error));
        SB_CHECK(SBAppendConstArgSetter(ops, gSB.sigSetHidden, hideOps, tracerL[i],   "setHidden:", cTrue, error));

        // showOps[i]: update geometry + visibility + dirty-gated text
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetFrame, showOps, boxOuterL[i], "setFrame:", es + offsetof(__typeof__(gVecShadow.enemies[0]), boxOuterFrame), idx2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, showOps, boxOuterL[i], "setHidden:", bHide, idx2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetFrame, showOps, boxInnerL[i], "setFrame:", es + offsetof(__typeof__(gVecShadow.enemies[0]), boxInnerFrame), idx2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, showOps, boxInnerL[i], "setHidden:", bHide, idx2, error));

        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetFrame, showOps, hpTrackL[i], "setFrame:", es + offsetof(__typeof__(gVecShadow.enemies[0]), hpTrackFrame), idx2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, showOps, hpTrackL[i], "setHidden:", bHide, idx2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetFrame, showOps, hpFillL[i], "setFrame:", es + offsetof(__typeof__(gVecShadow.enemies[0]), hpFillFrame), idx2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetBgCol, showOps, hpFillL[i], "setBackgroundColor:", es + offsetof(__typeof__(gVecShadow.enemies[0]), hpFillCGCol), idx2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, showOps, hpFillL[i], "setHidden:", bHide, idx2, error));

        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetPos, showOps, nameL[i], "setPosition:", es + offsetof(__typeof__(gVecShadow.enemies[0]), namePos), idx2, error));
        SB_CHECK(SBAppendDirtyCStringTextUpdater(ops, showOps, keepAlive, noopOps, nameL[i], oneNum,
                                                 es + offsetof(__typeof__(gVecShadow.enemies[0]), nameDirtyIdx),
                                                 es + offsetof(__typeof__(gVecShadow.enemies[0]), nameStrScratch),
                                                 es + offsetof(__typeof__(gVecShadow.enemies[0]), nameChosenOps),
                                                 es + offsetof(__typeof__(gVecShadow.enemies[0]), nameCStr),
                                                 selBoxVA, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, showOps, nameL[i], "setHidden:", bHide, idx2, error));

        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetPos, showOps, distL[i], "setPosition:", es + offsetof(__typeof__(gVecShadow.enemies[0]), distPos), idx2, error));
        SB_CHECK(SBAppendDirtyCStringTextUpdater(ops, showOps, keepAlive, noopOps, distL[i], oneNum,
                                                 es + offsetof(__typeof__(gVecShadow.enemies[0]), distDirtyIdx),
                                                 es + offsetof(__typeof__(gVecShadow.enemies[0]), distStrScratch),
                                                 es + offsetof(__typeof__(gVecShadow.enemies[0]), distChosenOps),
                                                 es + offsetof(__typeof__(gVecShadow.enemies[0]), distCStr),
                                                 selBoxVA, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, showOps, distL[i], "setHidden:", bHide, idx2, error));

        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetBounds, showOps, tracerL[i], "setBounds:", es + offsetof(__typeof__(gVecShadow.enemies[0]), tracerBounds), idx2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetTx, showOps, tracerL[i], "setAffineTransform:", es + offsetof(__typeof__(gVecShadow.enemies[0]), tracerTx), idx2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, showOps, tracerL[i], "setHidden:", tHide, idx2, error));

        SB_CHECK(SBAppendBranchDispatch(ops, frameOps, sTbl,
                                        es + offsetof(__typeof__(gVecShadow.enemies[0]), skipSlotIdx),
                                        es + offsetof(__typeof__(gVecShadow.enemies[0]), chosenSlotOps),
                                        selBoxVA, error));
    }

    // Skeleton segment slots 0..HUD_MAX_SKEL_SEGS-1 (group-gated + 5x12 chunk-branched to skip hidden/unused invocations)
    {
        uint64_t skelAllOps = 0, skelGrpTbl = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &skelAllOps, error) && skelAllOps);
        SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &skelGrpTbl, error) && skelGrpTbl);
        SB_CHECK(SBKeep(ops, keepAlive, skelAllOps, error) && SBKeep(ops, keepAlive, skelGrpTbl, error));
        SB_CHECK(ops->sendMsg(ops->ctx, skelGrpTbl, "addObject:", 1, skelAllOps, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, skelGrpTbl, "addObject:", 1, noopOps, 0, 0, 0, NULL, error));

        uint64_t cTrue = gSB.ctrlVA + kSBCtrlConstTrue8;
        for (int c = 0; c < 5; ++c) {
            uint64_t chShow = 0, chHide = 0, chTbl = 0;
            SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &chShow, error) && chShow);
            SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &chHide, error) && chHide);
            SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &chTbl, error) && chTbl);
            SB_CHECK(SBKeep(ops, keepAlive, chShow, error) && SBKeep(ops, keepAlive, chHide, error) && SBKeep(ops, keepAlive, chTbl, error));
            SB_CHECK(ops->sendMsg(ops->ctx, chTbl, "addObject:", 1, chShow, 0, 0, 0, NULL, error));
            SB_CHECK(ops->sendMsg(ops->ctx, chTbl, "addObject:", 1, chHide, 0, 0, 0, NULL, error));

            int kStart = c * 12;
            int kEnd = kStart + 12;
            if (kEnd > HUD_MAX_SKEL_SEGS) kEnd = HUD_MAX_SKEL_SEGS;
            for (int k = kStart; k < kEnd; ++k) {
                uint64_t ss = v + offsetof(SBVectorArenaLayout, skel) + (uint64_t)k * sizeof(gVecShadow.skel[0]);
                SB_CHECK(SBAppendConstArgSetter(ops, gSB.sigSetHidden, chHide, skelL[k], "setHidden:", cTrue, error));
                SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetBounds, chShow, skelL[k], "setBounds:", ss + offsetof(__typeof__(gVecShadow.skel[0]), bounds), idx2, error));
                SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetTx, chShow, skelL[k], "setAffineTransform:", ss + offsetof(__typeof__(gVecShadow.skel[0]), tx), idx2, error));
                SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetBgCol, chShow, skelL[k], "setBackgroundColor:", ss + offsetof(__typeof__(gVecShadow.skel[0]), bgCGCol), idx2, error));
                SB_CHECK(SBAppendSlotArgSetter(ops, gSB.sigSetHidden, chShow, skelL[k], "setHidden:", ss + offsetof(__typeof__(gVecShadow.skel[0]), hidden), idx2, error));
            }
            SB_CHECK(SBAppendBranchDispatch(ops, skelAllOps, chTbl,
                                            v + offsetof(SBVectorArenaLayout, skelChunkSkipIdx[c]),
                                            v + offsetof(SBVectorArenaLayout, skelChunkChosenOps[c]),
                                            selBoxVA, error));
        }

        SB_CHECK(SBAppendBranchDispatch(ops, frameOps, skelGrpTbl,
                                        v + offsetof(SBVectorArenaLayout, skelGroupSkipIdx),
                                        v + offsetof(SBVectorArenaLayout, skelGroupChosenOps),
                                        selBoxVA, error));
    }

    if (caTxCls) {
        uint64_t invCommit = SBCreateInv(ops, invCls, caTxCls, "commit", 0, error);
        if (invCommit) ops->sendMsg(ops->ctx, frameOps, "addObject:", 1, invCommit, 0, 0, 0, NULL, error);
    }

    // Hide-from-capture sequence branch
    if (secField) {
        uint64_t hideCapOps = 0, hideBranchTable = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &hideCapOps, error) && hideCapOps);
        SB_CHECK(ops->sendMsg(ops->ctx, marrCls, "new", 0, 0, 0, 0, 0, &hideBranchTable, error) && hideBranchTable);
        SB_CHECK(SBKeep(ops, keepAlive, hideCapOps, error) && SBKeep(ops, keepAlive, hideBranchTable, error));
        SB_CHECK(ops->sendMsg(ops->ctx, hideBranchTable, "addObject:", 1, hideCapOps, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, hideBranchTable, "addObject:", 1, noopOps, 0, 0, 0, NULL, error));

        SB_CHECK(SBAppendDynamicCallRet(ops, hideCapOps, gSB.sigUllVal, zeroNum, gSB.ctrlVA + kSBCtrlScratchHidePub,
                                        "unsignedLongLongValue", 0, gSB.ctrlVA + kSBCtrlHideAckSeq, error));
        uint64_t sigSec = 0;
        uint64_t selSec = ops->sel(ops->ctx, "setSecureTextEntry:");
        if (selSec) ops->sendMsg(ops->ctx, secField, "methodSignatureForSelector:", 1, selSec, 0, 0, 0, &sigSec, error);
        SB_CHECK(SBAppendSlotArgSetter(ops, sigSec ?: gSB.sigSetHidden, hideCapOps, secField,
                                       "setSecureTextEntry:", gSB.ctrlVA + kSBCtrlHideCapture, idx2, error));

        SB_CHECK(SBAppendDynamicCallRet(ops, tickOps, 0, numCls, 0, "numberWithUnsignedLongLong:",
                                        gSB.ctrlVA + kSBCtrlHidePubSeq, gSB.ctrlVA + kSBCtrlScratchHidePub, error));
        SB_CHECK(SBAppendDynamicCallRet(ops, tickOps, 0, numCls, 0, "numberWithUnsignedLongLong:",
                                        gSB.ctrlVA + kSBCtrlHideAckSeq, gSB.ctrlVA + kSBCtrlScratchHideAck, error));
        SB_CHECK(SBAppendDynamicCallRet(ops, tickOps, 0, zeroNum, gSB.ctrlVA + kSBCtrlScratchHidePub,
                                        "isEqualToNumber:", gSB.ctrlVA + kSBCtrlScratchHideAck, gSB.ctrlVA + kSBCtrlHideIsEqualU64, error));
        SB_CHECK(SBAppendBranchDispatch(ops, tickOps, hideBranchTable, gSB.ctrlVA + kSBCtrlHideIsEqualU64,
                                        gSB.ctrlVA + kSBCtrlChosenHideOps, selBoxVA, error));
    }

    // Main tickOps: `pubSeq == ackSeq ? noopOps : frameOps` + activeInterfaceOrientation readback
    SB_CHECK(SBAppendDynamicCallRet(ops, tickOps, 0, numCls, 0, "numberWithUnsignedLongLong:",
                                    gSB.ctrlVA + kSBCtrlPubSeq, gSB.ctrlVA + kSBCtrlScratchPubNum, error));
    SB_CHECK(SBAppendDynamicCallRet(ops, tickOps, 0, numCls, 0, "numberWithUnsignedLongLong:",
                                    gSB.ctrlVA + kSBCtrlAckSeq, gSB.ctrlVA + kSBCtrlScratchAckNum, error));
    SB_CHECK(SBAppendDynamicCallRet(ops, tickOps, 0, zeroNum, gSB.ctrlVA + kSBCtrlScratchPubNum,
                                    "isEqualToNumber:", gSB.ctrlVA + kSBCtrlScratchAckNum, gSB.ctrlVA + kSBCtrlIsEqualU64, error));
    SB_CHECK(SBAppendBranchDispatch(ops, tickOps, branchTable, gSB.ctrlVA + kSBCtrlIsEqualU64,
                                    gSB.ctrlVA + kSBCtrlChosenOps, selBoxVA, error));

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

    // 8. VSync-locked CADisplayLink (preferredFramesPerSecond=120) on CFRunLoopGetMain (fallback 120Hz NSTimer)
    uint64_t masterInv = SBCreateInv(ops, invCls, tickOps, "makeObjectsPerformSelector:", keepAlive, error);
    SB_CHECK(masterInv);
    SB_CHECK(ops->sendMsg(ops->ctx, masterInv, "setArgument:atIndex:", 2, selBoxVA, 2, 0, 0, NULL, error));

    SB_PROG(0.95f, @"Đang gắn VSync CADisplayLink GPU trên SpringBoard...");
    SB_CHECK(ops->sendMsg(ops->ctx, masterInv, "invoke", 0, 0, 0, 0, 0, NULL, error));

    uint64_t cadlCls = ops->nsClass(ops->ctx, "CADisplayLink", error);
    uint64_t dlObj = 0;
    if (cadlCls && tickInvokeSel) {
        ops->sendMsg(ops->ctx, cadlCls, "displayLinkWithTarget:selector:", 2, masterInv, tickInvokeSel, 0, 0, &dlObj, error);
    }
    BOOL usedDisplayLink = NO;
    if (dlObj) {
        SB_CHECK(SBKeep(ops, keepAlive, dlObj, error));
        uint64_t prefFpsSel = ops->sel(ops->ctx, "setPreferredFramesPerSecond:");
        uint64_t canPrefFps = 0;
        if (prefFpsSel &&
            ops->sendMsg(ops->ctx, dlObj, "respondsToSelector:", 1, prefFpsSel, 0, 0, 0, &canPrefFps, error) &&
            (canPrefFps & 0xff)) {
            ops->sendMsg(ops->ctx, dlObj, "setPreferredFramesPerSecond:", 1, 120, 0, 0, 0, NULL, error);
        }
        uint64_t mainNSRL = 0;
        if (ops->sendMsg(ops->ctx, rlCls, "mainRunLoop", 0, 0, 0, 0, 0, &mainNSRL, error) && mainNSRL) {
            uint64_t modeObj = rlCommonModes ?: SBMakeStr(ops, strCls, keepAlive, "kCFRunLoopCommonModes", error);
            if (modeObj) {
                ops->sendMsg(ops->ctx, dlObj, "addToRunLoop:forMode:", 2, mainNSRL, modeObj, 0, 0, NULL, error);
                usedDisplayLink = YES;
            }
        }
    }
    if (!usedDisplayLink) {
        SB_CHECK(atofFn != 0);
        char timerRateBuf[16] = "0.0083";
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTempCStr, timerRateBuf, sizeof("0.0083")));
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
                if (modeObj) ops->sendMsg(ops->ctx, mainNSRL, "addTimer:forMode:", 2, timerObj, modeObj, 0, 0, NULL, error);
            }
        }
    }

    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setHidden:", 1, 0, 0, 0, 0, NULL, error));
    SB_PROG(1.00f, @"Hoàn tất! Vector GPU ESP 3x VSync đã sẵn sàng.");
    SB_LOG(@"[SB] 3/3 Hoàn tất! Vector GPU ESP %.0fx (%s, %u RPCs) sẵn sàng.",
           scale, usedDisplayLink ? "VSync CADisplayLink" : "120Hz Timer", gSB.rpcCount);
    return YES;
}

#pragma mark - Delta Vector Arena Writer Helpers

static inline BOOL SBEqBytes(const void *a, const void *b, size_t n) {
    return memcmp(a, b, n) == 0;
}

static BOOL SBWriteDelta(uint64_t offset, const void *newVal, void *shadowVal, size_t size) {
    if (SBEqBytes(newVal, shadowVal, size)) return NO;
    if (!FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.vecVA + offset, newVal, size)) {
        return NO;
    }
    memcpy(shadowVal, newVal, size);
    return YES;
}

static void _SBOverlayPublishSeqLocked(void) {
    uint64_t nextSeq = ++gSB.pubSeq;
    if (nextSeq == 0) nextSeq = ++gSB.pubSeq;
    FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlPubSeq, &nextSeq, sizeof(nextSeq));
}

static void _SBOverlayClearVectorLocked(void) {
    if (!gSB.started || !gSB.vecVA || !gVecShadowValid) return;
    BOOL changed = NO;
    uint8_t rootHide = 1;
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, espRootHidden), &rootHide, &gVecShadow.espRootHidden, 1);
    uint8_t fovHide = 1;
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, fovHidden), &fovHide, &gVecShadow.fovHidden, 1);
    uint8_t hdrHide = 1;
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, headerHidden), &hdrHide, &gVecShadow.headerHidden, 1);
    for (int i = 0; i < HUD_MAX_ESP_ENEMIES; ++i) {
        uint64_t es = offsetof(SBVectorArenaLayout, enemies) + (uint64_t)i * sizeof(gVecShadow.enemies[0]);
        uint64_t skip = 1ULL;
        changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), skipSlotIdx), &skip, &gVecShadow.enemies[i].skipSlotIdx, 8);
    }
    uint64_t skSkip = 1ULL;
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, skelGroupSkipIdx), &skSkip, &gVecShadow.skelGroupSkipIdx, 8);
    for (int c = 0; c < 5; ++c) {
        changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, skelChunkSkipIdx[c]), &skSkip, &gVecShadow.skelChunkSkipIdx[c], 8);
    }
    for (int k = 0; k < HUD_MAX_SKEL_SEGS; ++k) {
        uint64_t ss = offsetof(SBVectorArenaLayout, skel) + (uint64_t)k * sizeof(gVecShadow.skel[0]);
        uint8_t h = 1;
        changed |= SBWriteDelta(ss + offsetof(__typeof__(gVecShadow.skel[0]), hidden), &h, &gVecShadow.skel[k].hidden, 1);
    }
    if (changed) _SBOverlayPublishSeqLocked();
}

static void _SBOverlayPushVectorLocked(const HUDVectorFrame *f) {
    if (!gSB.started || !gSB.vecVA || !gVecShadowValid) return;
    if (!f || !f->hasDrawable || !gSB.active) {
        _SBOverlayClearVectorLocked();
        return;
    }

    BOOL changed = NO;
    uint8_t rootHide = 0;
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, espRootHidden), &rootHide, &gVecShadow.espRootHidden, 1);

    CGRect canvasB = CGRectMake(0.0, 0.0, f->logicalSize.width, f->logicalSize.height);
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, canvasBounds), &canvasB, &gVecShadow.canvasBounds, sizeof(canvasB));

    CGAffineTransform canvasTx = CGAffineTransformIdentity;
    if (f->uiOrientation == 3) {
        canvasTx = (CGAffineTransform){0.0, 1.0, -1.0, 0.0, 0.0, 0.0};
    } else if (f->uiOrientation == 4) {
        canvasTx = (CGAffineTransform){0.0, -1.0, 1.0, 0.0, 0.0, 0.0};
    }
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, canvasTx), &canvasTx, &gVecShadow.canvasTx, sizeof(canvasTx));

    // Groups
    uint8_t bH = f->showBoxesGroup   ? 0 : 1;
    uint8_t hH = f->showHPGroup      ? 0 : 1;
    uint8_t nH = f->showNamesGroup   ? 0 : 1;
    uint8_t dH = f->showDistsGroup   ? 0 : 1;
    uint8_t tH = f->showTracersGroup ? 0 : 1;
    uint8_t sH = f->showSkelGroup    ? 0 : 1;
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, boxesGroupHidden),   &bH, &gVecShadow.boxesGroupHidden, 1);
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, hpGroupHidden),      &hH, &gVecShadow.hpGroupHidden, 1);
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, namesGroupHidden),   &nH, &gVecShadow.namesGroupHidden, 1);
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, distsGroupHidden),   &dH, &gVecShadow.distsGroupHidden, 1);
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, tracersGroupHidden), &tH, &gVecShadow.tracersGroupHidden, 1);
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, skelGroupHidden),    &sH, &gVecShadow.skelGroupHidden, 1);

    // FOV Circle
    uint8_t fovHide = f->showFov ? 0 : 1;
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, fovHidden), &fovHide, &gVecShadow.fovHidden, 1);
    if (f->showFov) {
        double fovR = (double)f->fovRadius;
        double fovOuterR = fovR + 0.55;
        CGRect fovOuterF = CGRectInset(f->fovFrame, -0.55, -0.55);
        uint64_t fovCol = f->fovLocked ? gSB.cgColRedBright : gSB.cgColWhite;
        changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, fovOuterFrame), &fovOuterF, &gVecShadow.fovOuterFrame, sizeof(fovOuterF));
        changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, fovOuterCornerRadius), &fovOuterR, &gVecShadow.fovOuterCornerRadius, 8);
        changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, fovFrame), &f->fovFrame, &gVecShadow.fovFrame, sizeof(f->fovFrame));
        changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, fovCornerRadius), &fovR, &gVecShadow.fovCornerRadius, 8);
        changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, fovBorderCGCol), &fovCol, &gVecShadow.fovBorderCGCol, 8);
    }

    // Header "Enemies: N"
    uint8_t hdrHide = f->showHeader ? 0 : 1;
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, headerHidden), &hdrHide, &gVecShadow.headerHidden, 1);
    if (f->showHeader) {
        changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, headerPos), &f->headerPos, &gVecShadow.headerPos, sizeof(f->headerPos));
        char hdrBuf[32] = {0};
        strlcpy(hdrBuf, f->headerText, sizeof(hdrBuf));
        if (!SBEqBytes(hdrBuf, gVecShadow.headerCStr, sizeof(hdrBuf))) {
            if (FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.vecVA + offsetof(SBVectorArenaLayout, headerCStr), hdrBuf, sizeof(hdrBuf))) {
                memcpy(gVecShadow.headerCStr, hdrBuf, sizeof(hdrBuf));
                uint64_t zDirty = 0ULL;
                FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.vecVA + offsetof(SBVectorArenaLayout, headerDirtyIdx), &zDirty, 8);
                changed = YES;
            }
        }
    }

    // Enemy slots 0..HUD_MAX_ESP_ENEMIES-1
    int cnt = (f->enemyCount < HUD_MAX_ESP_ENEMIES) ? f->enemyCount : HUD_MAX_ESP_ENEMIES;
    for (int i = 0; i < HUD_MAX_ESP_ENEMIES; ++i) {
        uint64_t es = offsetof(SBVectorArenaLayout, enemies) + (uint64_t)i * sizeof(gVecShadow.enemies[0]);
        if (i >= cnt) {
            uint64_t skip = 1ULL;
            changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), skipSlotIdx), &skip, &gVecShadow.enemies[i].skipSlotIdx, 8);
            continue;
        }
        const HUDVectorEnemy *e = &f->enemies[i];
        uint64_t skip = 0ULL;
        changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), skipSlotIdx), &skip, &gVecShadow.enemies[i].skipSlotIdx, 8);

        uint8_t boxH = e->showBox ? 0 : 1;
        changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), boxHidden), &boxH, &gVecShadow.enemies[i].boxHidden, 1);
        if (e->showBox) {
            changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), boxOuterFrame), &e->boxOuterFrame, &gVecShadow.enemies[i].boxOuterFrame, sizeof(CGRect));
            changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), boxInnerFrame), &e->boxInnerFrame, &gVecShadow.enemies[i].boxInnerFrame, sizeof(CGRect));

            if (f->showHPGroup) {
                uint64_t hpCol = gSB.cgColHpGreen;
                if (e->hpBand == 1) hpCol = gSB.cgColHpOrange;
                else if (e->hpBand == 2) hpCol = gSB.cgColHpYellow;
                else if (e->hpBand == 3) hpCol = gSB.cgColHpRed;
                changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), hpTrackFrame), &e->hpTrackFrame, &gVecShadow.enemies[i].hpTrackFrame, sizeof(CGRect));
                changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), hpFillFrame),  &e->hpFillFrame,  &gVecShadow.enemies[i].hpFillFrame,  sizeof(CGRect));
                changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), hpFillCGCol),  &hpCol, &gVecShadow.enemies[i].hpFillCGCol, 8);
            }
            if (f->showNamesGroup) {
                changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), namePos), &e->namePos, &gVecShadow.enemies[i].namePos, sizeof(CGPoint));
                char nBuf[32] = {0};
                strlcpy(nBuf, e->name, sizeof(nBuf));
                if (!SBEqBytes(nBuf, gVecShadow.enemies[i].nameCStr, sizeof(nBuf))) {
                    if (FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.vecVA + es + offsetof(__typeof__(gVecShadow.enemies[0]), nameCStr), nBuf, sizeof(nBuf))) {
                        memcpy(gVecShadow.enemies[i].nameCStr, nBuf, sizeof(nBuf));
                        uint64_t zDirty = 0ULL;
                        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.vecVA + es + offsetof(__typeof__(gVecShadow.enemies[0]), nameDirtyIdx), &zDirty, 8);
                        changed = YES;
                    }
                }
            }
            if (f->showDistsGroup) {
                changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), distPos), &e->distPos, &gVecShadow.enemies[i].distPos, sizeof(CGPoint));
                char dBuf[16] = {0};
                strlcpy(dBuf, e->distStr, sizeof(dBuf));
                if (!SBEqBytes(dBuf, gVecShadow.enemies[i].distCStr, sizeof(dBuf))) {
                    if (FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.vecVA + es + offsetof(__typeof__(gVecShadow.enemies[0]), distCStr), dBuf, sizeof(dBuf))) {
                        memcpy(gVecShadow.enemies[i].distCStr, dBuf, sizeof(dBuf));
                        uint64_t zDirty = 0ULL;
                        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.vecVA + es + offsetof(__typeof__(gVecShadow.enemies[0]), distDirtyIdx), &zDirty, 8);
                        changed = YES;
                    }
                }
            }
        }

        uint8_t trH = e->showTracer ? 0 : 1;
        changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), tracerHidden), &trH, &gVecShadow.enemies[i].tracerHidden, 1);
        if (e->showTracer) {
            CGRect tb = CGRectMake(0.0, 0.0, e->tracerLen, 2.3);
            CGAffineTransform ttx = {e->tracerCos, e->tracerSin, -e->tracerSin, e->tracerCos, e->tracerMid.x, e->tracerMid.y};
            changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), tracerBounds), &tb, &gVecShadow.enemies[i].tracerBounds, sizeof(CGRect));
            changed |= SBWriteDelta(es + offsetof(__typeof__(gVecShadow.enemies[0]), tracerTx), &ttx, &gVecShadow.enemies[i].tracerTx, sizeof(CGAffineTransform));
        }
    }

    // Skeleton segments 0..HUD_MAX_SKEL_SEGS-1 (skip all 240 invocations when group hidden / 0 segs)
    int scnt = (f->showSkelGroup && f->skelSegCount > 0)
        ? ((f->skelSegCount < HUD_MAX_SKEL_SEGS) ? f->skelSegCount : HUD_MAX_SKEL_SEGS)
        : 0;
    uint64_t skGrpSkip = (scnt > 0) ? 0ULL : 1ULL;
    changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, skelGroupSkipIdx), &skGrpSkip, &gVecShadow.skelGroupSkipIdx, 8);
    for (int c = 0; c < 5; ++c) {
        uint64_t chSkip = (c * 12 < scnt) ? 0ULL : 1ULL;
        changed |= SBWriteDelta(offsetof(SBVectorArenaLayout, skelChunkSkipIdx[c]), &chSkip, &gVecShadow.skelChunkSkipIdx[c], 8);
    }
    if (scnt > 0) {
        for (int k = 0; k < HUD_MAX_SKEL_SEGS; ++k) {
            uint64_t ss = offsetof(SBVectorArenaLayout, skel) + (uint64_t)k * sizeof(gVecShadow.skel[0]);
            if (k >= scnt) {
                uint8_t h = 1;
                changed |= SBWriteDelta(ss + offsetof(__typeof__(gVecShadow.skel[0]), hidden), &h, &gVecShadow.skel[k].hidden, 1);
                continue;
            }
            const HUDVectorSkelSeg *s = &f->skelSegs[k];
            uint8_t h = 0;
            uint64_t col = s->occluded ? gSB.cgColRedBright : gSB.cgColWhite;
            CGRect sb = CGRectMake(0.0, 0.0, s->len, 2.4);
            CGAffineTransform stx = {s->cosA, s->sinA, -s->sinA, s->cosA, s->mid.x, s->mid.y};
            changed |= SBWriteDelta(ss + offsetof(__typeof__(gVecShadow.skel[0]), bounds), &sb, &gVecShadow.skel[k].bounds, sizeof(CGRect));
            changed |= SBWriteDelta(ss + offsetof(__typeof__(gVecShadow.skel[0]), tx), &stx, &gVecShadow.skel[k].tx, sizeof(CGAffineTransform));
            changed |= SBWriteDelta(ss + offsetof(__typeof__(gVecShadow.skel[0]), bgCGCol), &col, &gVecShadow.skel[k].bgCGCol, 8);
            changed |= SBWriteDelta(ss + offsetof(__typeof__(gVecShadow.skel[0]), hidden), &h, &gVecShadow.skel[k].hidden, 1);
        }
    }

    if (changed) {
        _SBOverlayPublishSeqLocked();
    }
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

    if (progress) progress(0.32f, @"Đang đọc kích thước & độ phân giải Retina...");
    __block CGSize screenSz = CGSizeZero;
    __block CGFloat screenSc = 3.0;
    void (^mainWork)(void) = ^{
        SBResolveScreenMetrics(&screenSz, &screenSc);
    };
    if ([NSThread isMainThread]) {
        mainWork();
    } else {
        dispatch_sync(dispatch_get_main_queue(), mainWork);
    }

    memset(&gSB, 0, sizeof(gSB));
    memset(&gVecShadow, 0, sizeof(gVecShadow));
    gVecShadowValid = NO;

    CGFloat w = fmin(screenSz.width, screenSz.height);
    CGFloat h = fmax(screenSz.width, screenSz.height);
    if (w < 300.0 || h < 500.0) {
        w = 390.0;
        h = 844.0;
    }
    gSB.portraitBounds = CGSizeMake(w, h);
    gSB.screenScale = screenSc;
    gSB.orientationMode = SBOrientationAuto;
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

    if (!ok || !gSB.ctrlVA || !gSB.vecVA) {
        if (outError) *outError = rcErr.localizedDescription ?: @"SpringBoard RemoteCall session aborted";
        memset(&gSB, 0, sizeof(gSB));
        memset(&gVecShadow, 0, sizeof(gVecShadow));
        gVecShadowValid = NO;
        return NO;
    }

    gSB.started = YES;
    gSB.active = YES;
    return YES;
}

void SBOverlaySetActive(BOOL active) {
    pthread_mutex_lock(&gSBPushLock);
    if (!gSB.started || !gSB.ctrlVA) {
        pthread_mutex_unlock(&gSBPushLock);
        return;
    }
    gSB.active = active;
    uint8_t ovHide = active ? 0 : 1;
    uint8_t testHide = (active && gSB.testOverlayEnabled) ? 0 : 1;
    FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &testHide, 1);
    FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
    if (!active) {
        _SBOverlayClearVectorLocked();
    } else {
        _SBOverlayPublishSeqLocked();
    }
    pthread_mutex_unlock(&gSBPushLock);
}

void SBOverlayPushVectorFrame(const HUDVectorFrame *frame) {
    pthread_mutex_lock(&gSBPushLock);
    _SBOverlayPushVectorLocked(frame);
    pthread_mutex_unlock(&gSBPushLock);
}

void SBOverlayClearVectorFrame(void) {
    pthread_mutex_lock(&gSBPushLock);
    _SBOverlayClearVectorLocked();
    pthread_mutex_unlock(&gSBPushLock);
}

static NSInteger SBResolveEffectiveOrientation(SBOrientationMode mode, int64_t uiOri, BOOL gameAttached) {
    static NSInteger sLastKnownLandOri = 3;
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
    uint8_t dump[0x120] = {0};
    if (!FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA, dump, sizeof(dump))) {
        return [NSString stringWithFormat:@"[SB-READBACK] đọc ctrlVA=%#llx thất bại", gSB.ctrlVA];
    }
    uint64_t pubSeq = 0, ackSeq = 0;
    memcpy(&pubSeq, dump + kSBCtrlPubSeq, 8);
    memcpy(&ackSeq, dump + kSBCtrlAckSeq, 8);
    int activeEnemies = 0, activeSkel = 0;
    for (int i = 0; i < HUD_MAX_ESP_ENEMIES; ++i) {
        if (gVecShadow.enemies[i].skipSlotIdx == 0ULL) activeEnemies++;
    }
    for (int k = 0; k < HUD_MAX_SKEL_SEGS; ++k) {
        if (gVecShadow.skel[k].hidden == 0) activeSkel++;
    }
    return [NSString stringWithFormat:
        @"[SB-READBACK] sbPID=%d win=%#llx vecRoot=%#llx vecVA=%#llx (%.0fx) | "
        @"slot(ovHide=%u testHide=%u rootHide=%u enemies=%d skel=%d) | sync(pub=%llu ack=%llu)",
        (int)gSB.target.pid, gSB.overlayWinVA, gSB.espRootLayerVA, gSB.vecVA, (double)gSB.screenScale,
        dump[kSBCtrlOverlayHidden], dump[kSBCtrlTestHidden], gVecShadow.espRootHidden,
        activeEnemies, activeSkel, pubSeq, ackSeq];
}

void SBOverlayResetState(void) {
    pthread_mutex_lock(&gSBPushLock);
    if (gSB.started && gSB.ctrlVA) {
        gSB.active = NO;
        uint8_t ovHide = 1, testHide = 1;
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTestHidden, &testHide, 1);
        FFProcMemWriteNoReadbackForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &ovHide, 1);
        _SBOverlayClearVectorLocked();
    }
    memset(&gSB, 0, sizeof(gSB));
    memset(&gVecShadow, 0, sizeof(gVecShadow));
    gVecShadowValid = NO;
    pthread_mutex_unlock(&gSBPushLock);
}
