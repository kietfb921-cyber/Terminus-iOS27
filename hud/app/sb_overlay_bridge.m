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

#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

static const size_t kSBFrameCapacity = 256 * 1024; // 256 KB per ping-pong PNG slot
static const size_t kSBCtrlArenaSize = 8192;       // 0x000..0x3FF slots, 0x400..0x1FFF scratch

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
    kSBCtrlIconPosXNum     = 0x050, // NSNumber *
    kSBCtrlIconPosYNum     = 0x058, // NSNumber *
    kSBCtrlScratchStatStr  = 0x060, // NSString *
    kSBCtrlScratchFovStr   = 0x068, // NSString *
    kSBCtrlBadgeStrBase    = 0x080, // 8 x uint64_t (NSString *)
    kSBCtrlBadgeColorBase  = 0x0C0, // 8 x uint64_t (UIColor *)
    kSBCtrlStatusCStr      = 0x200, // char[128]
    kSBCtrlFovCStr         = 0x280, // char[64]
    kSBCtrlTempCStr        = 0x300, // char[256]
    kSBCtrlBumpBase        = 0x400, // bump allocations inside SpringBoard
};

static struct {
    BOOL started;
    FFTargetProcessInfo target;

    CGSize portraitBounds;
    uint64_t ctrlVA;
    uint64_t bumpCursor;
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

    uint64_t iconPosXVA[4];
    uint64_t iconPosYVA[4];

    // Cached KVC keyPath strings (created once and retained in keepAlive)
    uint64_t kBW, kBH, kPX, kPY, kCornerRadius, kBorderWidth;

    uint64_t blankPngLen;
    uint8_t blankPngBytes[128];

    uint64_t lastHandledEventCount;
    BOOL menuOpen;
    SBIconPreset iconPreset;
    SBOrientationMode orientationMode;
    SBIconPreset lastAppliedPreset;
    float lastObservedSliderFOV;
    float lastDisplayedFOV;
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

/// Verifies every UIKit, KVC, NSInvocation, and NSTimer pattern on the active iOS 27 runtime
/// inside AstraHUD before pausing or touching SpringBoard.
static BOOL SBRunLocalUIKitPreflight(CGSize *outScreenSize, NSString **outError) {
    @try {
        UIWindowScene *scene = SBActiveForegroundScene();
        if (outScreenSize) {
            if (scene) {
                *outScreenSize = scene.screen.bounds.size;
            } else {
                *outScreenSize = CGSizeMake(390.0, 844.0);
            }
        }

        UIImage *img = [UIImage imageWithData:SBBuildMinimalTransparentPNG()];
        UIImage *sym = [UIImage systemImageNamed:@"scope"];
        UIImageView *iv = [[UIImageView alloc] init];
        [iv.layer setValue:@(100.0) forKeyPath:@"bounds.size.width"];
        [iv.layer setValue:@(100.0) forKeyPath:@"bounds.size.height"];
        [iv.layer setValue:@(50.0) forKeyPath:@"position.x"];
        [iv.layer setValue:@(50.0) forKeyPath:@"position.y"];

        UIWindow *testWin = scene ? [[UIWindow alloc] initWithWindowScene:scene] : nil;
        if (testWin) {
            [testWin.layer setValue:@(56.0) forKeyPath:@"bounds.size.width"];
            [testWin.layer setValue:@(56.0) forKeyPath:@"bounds.size.height"];
            [testWin.layer setValue:@(44.0) forKeyPath:@"position.x"];
            [testWin.layer setValue:@(120.0) forKeyPath:@"position.y"];
            [testWin setWindowLevel:999999.0];

            UIView *card = [[UIView alloc] init];
            [card.layer setValue:@(56.0) forKeyPath:@"bounds.size.width"];
            [card.layer setValue:@(56.0) forKeyPath:@"bounds.size.height"];
            [card.layer setValue:@(28.0) forKeyPath:@"position.x"];
            [card.layer setValue:@(28.0) forKeyPath:@"position.y"];
            [card.layer setValue:@(28.0) forKey:@"cornerRadius"];
            [card.layer setValue:@(1.5) forKey:@"borderWidth"];
            [card.layer setBorderColor:[UIColor.systemCyanColor colorWithAlphaComponent:0.7].CGColor];
            [testWin addSubview:card];
        }

        UILabel *lbl = [[UILabel alloc] init];
        UISlider *slider = [[UISlider alloc] init];
        [slider setValue:@(50.0) forKey:@"minimumValue"];
        [slider setValue:@(115.0) forKey:@"maximumValue"];
        [slider setValue:@(60.0) forKey:@"value"];

        uint64_t slotData = 0, slotImg = 0, slotStr = 0;
        NSInteger sceneOri = 1;
        float sliderOut = 0.0f;
        const char *testCStr = "Preflight OK";

        NSMutableArray *ops = [NSMutableArray new];
        NSData *pngData = SBBuildMinimalTransparentPNG();
        void *rawBuf = calloc(1, 512);
        memcpy(rawBuf, pngData.bytes, pngData.length);
        void *bufPtrVal = rawBuf;
        NSUInteger bufLenVal = pngData.length;
        BOOL bNo = NO;
        NSInteger idx2 = 2, idx3 = 3;

        NSInvocation *invData = [NSInvocation invocationWithMethodSignature:[NSData methodSignatureForSelector:@selector(dataWithBytesNoCopy:length:freeWhenDone:)]];
        [invData setTarget:[NSData class]];
        [invData setSelector:@selector(dataWithBytesNoCopy:length:freeWhenDone:)];
        [invData setArgument:&bNo atIndex:4];

        NSInvocation *invDataBindPtr = [NSInvocation invocationWithMethodSignature:[invData methodSignatureForSelector:@selector(setArgument:atIndex:)]];
        [invDataBindPtr setTarget:invData];
        [invDataBindPtr setSelector:@selector(setArgument:atIndex:)];
        void *pBufPtrVal = &bufPtrVal;
        [invDataBindPtr setArgument:&pBufPtrVal atIndex:2];
        [invDataBindPtr setArgument:&idx2 atIndex:3];

        NSInvocation *invDataBindLen = [NSInvocation invocationWithMethodSignature:[invData methodSignatureForSelector:@selector(setArgument:atIndex:)]];
        [invDataBindLen setTarget:invData];
        [invDataBindLen setSelector:@selector(setArgument:atIndex:)];
        void *pBufLenVal = &bufLenVal;
        [invDataBindLen setArgument:&pBufLenVal atIndex:2];
        [invDataBindLen setArgument:&idx3 atIndex:3];

        NSInvocation *invDataRet = [NSInvocation invocationWithMethodSignature:[invData methodSignatureForSelector:@selector(getReturnValue:)]];
        [invDataRet setTarget:invData];
        [invDataRet setSelector:@selector(getReturnValue:)];
        void *pSlotData = &slotData;
        [invDataRet setArgument:&pSlotData atIndex:2];

        NSInvocation *invImg = [NSInvocation invocationWithMethodSignature:[UIImage methodSignatureForSelector:@selector(imageWithData:)]];
        [invImg setTarget:[UIImage class]];
        [invImg setSelector:@selector(imageWithData:)];
        NSInvocation *invImgBind = [NSInvocation invocationWithMethodSignature:[invImg methodSignatureForSelector:@selector(setArgument:atIndex:)]];
        [invImgBind setTarget:invImg];
        [invImgBind setSelector:@selector(setArgument:atIndex:)];
        [invImgBind setArgument:&pSlotData atIndex:2];
        [invImgBind setArgument:&idx2 atIndex:3];
        NSInvocation *invImgRet = [NSInvocation invocationWithMethodSignature:[invImg methodSignatureForSelector:@selector(getReturnValue:)]];
        [invImgRet setTarget:invImg];
        [invImgRet setSelector:@selector(getReturnValue:)];
        void *pSlotImg = &slotImg;
        [invImgRet setArgument:&pSlotImg atIndex:2];

        NSInvocation *invSetImg = [NSInvocation invocationWithMethodSignature:[iv methodSignatureForSelector:@selector(setImage:)]];
        [invSetImg setTarget:iv];
        [invSetImg setSelector:@selector(setImage:)];
        NSInvocation *invBindImg = [NSInvocation invocationWithMethodSignature:[invSetImg methodSignatureForSelector:@selector(setArgument:atIndex:)]];
        [invBindImg setTarget:invSetImg];
        [invBindImg setSelector:@selector(setArgument:atIndex:)];
        [invBindImg setArgument:&pSlotImg atIndex:2];
        [invBindImg setArgument:&idx2 atIndex:3];

        NSInvocation *invStr = [NSInvocation invocationWithMethodSignature:[NSString methodSignatureForSelector:@selector(stringWithUTF8String:)]];
        [invStr setTarget:[NSString class]];
        [invStr setSelector:@selector(stringWithUTF8String:)];
        [invStr setArgument:&testCStr atIndex:2];
        NSInvocation *invStrRet = [NSInvocation invocationWithMethodSignature:[invStr methodSignatureForSelector:@selector(getReturnValue:)]];
        [invStrRet setTarget:invStr];
        [invStrRet setSelector:@selector(getReturnValue:)];
        void *pSlotStr = &slotStr;
        [invStrRet setArgument:&pSlotStr atIndex:2];

        NSInvocation *invSetTxt = [NSInvocation invocationWithMethodSignature:[lbl methodSignatureForSelector:@selector(setText:)]];
        [invSetTxt setTarget:lbl];
        [invSetTxt setSelector:@selector(setText:)];
        NSInvocation *invBindTxt = [NSInvocation invocationWithMethodSignature:[invSetTxt methodSignatureForSelector:@selector(setArgument:atIndex:)]];
        [invBindTxt setTarget:invSetTxt];
        [invBindTxt setSelector:@selector(setArgument:atIndex:)];
        [invBindTxt setArgument:&pSlotStr atIndex:2];
        [invBindTxt setArgument:&idx2 atIndex:3];

        NSInvocation *invSld = [NSInvocation invocationWithMethodSignature:[slider methodSignatureForSelector:@selector(value)]];
        [invSld setTarget:slider];
        [invSld setSelector:@selector(value)];
        NSInvocation *invSldRet = [NSInvocation invocationWithMethodSignature:[invSld methodSignatureForSelector:@selector(getReturnValue:)]];
        [invSldRet setTarget:invSld];
        [invSldRet setSelector:@selector(getReturnValue:)];
        void *pFlt = &sliderOut;
        [invSldRet setArgument:&pFlt atIndex:2];

        [ops addObject:invDataBindPtr];
        [ops addObject:invDataBindLen];
        [ops addObject:invData];
        [ops addObject:invDataRet];
        [ops addObject:invImgBind];
        [ops addObject:invImg];
        [ops addObject:invImgRet];
        [ops addObject:invBindImg];
        [ops addObject:invSetImg];
        [ops addObject:invStr];
        [ops addObject:invStrRet];
        [ops addObject:invBindTxt];
        [ops addObject:invSetTxt];
        [ops addObject:invSld];
        [ops addObject:invSldRet];

        if (scene) {
            NSInvocation *invOri = [NSInvocation invocationWithMethodSignature:[scene methodSignatureForSelector:@selector(interfaceOrientation)]];
            [invOri setTarget:scene];
            [invOri setSelector:@selector(interfaceOrientation)];
            NSInvocation *invOriRet = [NSInvocation invocationWithMethodSignature:[invOri methodSignatureForSelector:@selector(getReturnValue:)]];
            [invOriRet setTarget:invOri];
            [invOriRet setSelector:@selector(getReturnValue:)];
            void *pOri = &sceneOri;
            [invOriRet setArgument:&pOri atIndex:2];
            [ops addObject:invOri];
            [ops addObject:invOriRet];
        }

        NSInvocation *masterInv = [NSInvocation invocationWithMethodSignature:[ops methodSignatureForSelector:@selector(makeObjectsPerformSelector:)]];
        [masterInv setTarget:ops];
        [masterInv setSelector:@selector(makeObjectsPerformSelector:)];
        SEL invSel = @selector(invoke);
        [masterInv setArgument:&invSel atIndex:2];

        if (testWin) {
            testWin.alpha = 0.01;
            [testWin setHidden:NO];
        }
        [NSTimer scheduledTimerWithTimeInterval:0.01 invocation:masterInv repeats:NO];
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
        if (testWin) {
            [testWin setHidden:YES];
            testWin.windowScene = nil;
        }

        free(rawBuf);
        if (!iv.image || !sym || ![lbl.text isEqualToString:@"Preflight OK"] ||
            fabsf(sliderOut - 60.0f) > 0.5f || !img) {
            if (outError) *outError = @"Local UIKit invocation preflight mismatch";
            return NO;
        }
        return YES;
    } @catch (NSException *ex) {
        if (outError) {
            *outError = [NSString stringWithFormat:@"Local UIKit preflight exception: %@ (%@)", ex.name, ex.reason];
        }
        return NO;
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
                          uint64_t fmt,
                          uint64_t strCls,
                          uint64_t keepAlive,
                          NSMutableDictionary<NSString *, NSNumber *> *numCache,
                          double val,
                          NSError **error) {
    char buf[64];
    snprintf(buf, sizeof(buf), "%.4f", val);
    NSString *key = numCache ? [NSString stringWithUTF8String:buf] : nil;
    if (key && numCache[key]) {
        return numCache[key].unsignedLongLongValue;
    }
    uint64_t s = SBMakeStr(ops, strCls, 0, buf, error);
    if (!s) return 0;
    uint64_t num = 0;
    if (!ops->sendMsg(ops->ctx, fmt, "numberFromString:", 1, s, 0, 0, 0, &num, error) || !num) return 0;
    uint64_t targetContainer = (key || keepAlive) ? keepAlive : 0;
    if (targetContainer && !SBKeep(ops, targetContainer, num, error)) return 0;
    if (key && numCache) {
        numCache[key] = @(num);
    }
    return num;
}

static uint64_t SBMakeAlphaColor(const RCSpringBoardSessionOps *ops,
                                 uint64_t baseColor,
                                 uint64_t atofFn,
                                 uint64_t keepAlive,
                                 const char *alphaStr,
                                 NSError **error) {
    if (!baseColor || !atofFn) return baseColor;
    char buf[16] = {0};
    strlcpy(buf, alphaStr, sizeof(buf));
    if (!FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTempCStr, buf, strlen(buf) + 1)) {
        return 0;
    }
    uint64_t arg = gSB.ctrlVA + kSBCtrlTempCStr;
    if (!ops->callFn(ops->ctx, atofFn, 1, &arg, NULL, error)) return 0;
    uint64_t col = 0;
    if (!ops->sendMsg(ops->ctx, baseColor, "colorWithAlphaComponent:", 0, 0, 0, 0, 0, &col, error) || !col) {
        return 0;
    }
    if (!SBKeep(ops, keepAlive, col, error)) return 0;
    return col;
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
                                   uint64_t fmt,
                                   uint64_t strCls,
                                   uint64_t keepAlive,
                                   NSMutableDictionary<NSString *, NSNumber *> *numCache,
                                   double cx, double cy, double w, double h,
                                   NSError **error) {
    uint64_t layer = 0;
    if (!ops->sendMsg(ops->ctx, viewObj, "layer", 0, 0, 0, 0, 0, &layer, error) || !layer) return NO;

    uint64_t nW = SBMakeNum(ops, fmt, strCls, keepAlive, numCache, w, error);
    uint64_t nH = SBMakeNum(ops, fmt, strCls, keepAlive, numCache, h, error);
    uint64_t nX = SBMakeNum(ops, fmt, strCls, keepAlive, numCache, cx, error);
    uint64_t nY = SBMakeNum(ops, fmt, strCls, keepAlive, numCache, cy, error);
    if (!nW || !nH || !nX || !nY) return NO;

    return ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nW, gSB.kBW, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nH, gSB.kBH, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nX, gSB.kPX, 0, 0, NULL, error) &&
           ops->sendMsg(ops->ctx, layer, "setValue:forKeyPath:", 2, nY, gSB.kPY, 0, 0, NULL, error);
}

static BOOL SBSetViewCornerAndBorder(const RCSpringBoardSessionOps *ops,
                                     uint64_t viewObj,
                                     uint64_t fmt,
                                     uint64_t strCls,
                                     uint64_t keepAlive,
                                     NSMutableDictionary<NSString *, NSNumber *> *numCache,
                                     double cornerRadius,
                                     double borderWidth,
                                     uint64_t borderUIColorObj,
                                     NSError **error) {
    uint64_t layer = 0;
    if (!ops->sendMsg(ops->ctx, viewObj, "layer", 0, 0, 0, 0, 0, &layer, error) || !layer) return NO;
    uint64_t nR = SBMakeNum(ops, fmt, strCls, keepAlive, numCache, cornerRadius, error);
    if (!nR || !ops->sendMsg(ops->ctx, layer, "setValue:forKey:", 2, nR, gSB.kCornerRadius, 0, 0, NULL, error)) {
        return NO;
    }
    if (borderWidth > 0.0 && borderUIColorObj) {
        uint64_t nBW = SBMakeNum(ops, fmt, strCls, keepAlive, numCache, borderWidth, error);
        if (!nBW || !ops->sendMsg(ops->ctx, layer, "setValue:forKey:", 2, nBW, gSB.kBorderWidth, 0, 0, NULL, error)) {
            return NO;
        }
        uint64_t cgColor = 0;
        if (!ops->sendMsg(ops->ctx, borderUIColorObj, "CGColor", 0, 0, 0, 0, 0, &cgColor, error) || !cgColor) {
            return NO;
        }
        if (!ops->sendMsg(ops->ctx, layer, "setBorderColor:", 1, cgColor, 0, 0, 0, NULL, error)) {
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

#pragma mark - Main Remote Setup Sequence

static BOOL SBRunSetupInSpringBoard(const RCSpringBoardSessionOps *ops,
                                    FFHUDSettings initialSettings,
                                    void (^progress)(float pct, NSString *stage),
                                    void (^logger)(NSString *line),
                                    NSError **error) {
    #define SB_LOG(fmt, ...) do { if (logger) logger([NSString stringWithFormat:fmt, ##__VA_ARGS__]); } while (0)
    #define SB_PROG(pct, st) do { if (progress) progress((pct), (st)); } while (0)

    uint64_t difftimeFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "difftime");
    uint64_t atofFn     = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "atof");
    uint64_t memsetFn   = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "memset");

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
    uint64_t fontCls   = ops->nsClass(ops->ctx, "UIFont", error);
    uint64_t imgCls    = ops->nsClass(ops->ctx, "UIImage", error);
    uint64_t dataCls   = ops->nsClass(ops->ctx, "NSData", error);
    uint64_t marrCls   = ops->nsClass(ops->ctx, "NSMutableArray", error);
    uint64_t strCls    = ops->nsClass(ops->ctx, "NSString", error);
    uint64_t fmtCls    = ops->nsClass(ops->ctx, "NSNumberFormatter", error);
    uint64_t locCls    = ops->nsClass(ops->ctx, "NSLocale", error);
    uint64_t invCls    = ops->nsClass(ops->ctx, "NSInvocation", error);
    uint64_t timerCls  = ops->nsClass(ops->ctx, "NSTimer", error);
    SB_CHECK(appCls && winCls && viewCls && ivCls && btnCls && lblCls && sliderCls &&
             colorCls && fontCls && imgCls && dataCls && marrCls && strCls && fmtCls &&
             locCls && invCls && timerCls);

    NSMutableDictionary<NSString *, NSNumber *> *numCache = [NSMutableDictionary dictionary];

    // 1. Control arena (8 KB) & permanent retained container
    SB_PROG(0.42f, @"Đang cấp phát bộ nhớ chia sẻ trên SpringBoard...");
    gSB.ctrlVA = SBAllocRemote(ops, kSBCtrlArenaSize, error);
    SB_CHECK(gSB.ctrlVA);
    if (memsetFn) {
        uint64_t margs[3] = {gSB.ctrlVA, 0, kSBCtrlArenaSize};
        SB_CHECK(ops->callFn(ops->ctx, memsetFn, 3, margs, NULL, error));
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

    // 3. Cached POSIX formatter, KVC keyPaths, palette colors, fonts & strings
    uint64_t fmt = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, fmtCls, "new", 0, 0, 0, 0, 0, &fmt, error) && fmt);
    SB_CHECK(SBKeep(ops, keepAlive, fmt, error));
    uint64_t locId = SBMakeStr(ops, strCls, keepAlive, "en_US_POSIX", error);
    uint64_t posixLoc = 0;
    if (locId && ops->sendMsg(ops->ctx, locCls, "localeWithLocaleIdentifier:", 1, locId, 0, 0, 0, &posixLoc, error) && posixLoc) {
        ops->sendMsg(ops->ctx, fmt, "setLocale:", 1, posixLoc, 0, 0, 0, NULL, error);
    }

    SB_CHECK((gSB.kBW = SBMakeStr(ops, strCls, keepAlive, "bounds.size.width", error)) != 0);
    SB_CHECK((gSB.kBH = SBMakeStr(ops, strCls, keepAlive, "bounds.size.height", error)) != 0);
    SB_CHECK((gSB.kPX = SBMakeStr(ops, strCls, keepAlive, "position.x", error)) != 0);
    SB_CHECK((gSB.kPY = SBMakeStr(ops, strCls, keepAlive, "position.y", error)) != 0);
    SB_CHECK((gSB.kCornerRadius = SBMakeStr(ops, strCls, keepAlive, "cornerRadius", error)) != 0);
    SB_CHECK((gSB.kBorderWidth  = SBMakeStr(ops, strCls, keepAlive, "borderWidth", error)) != 0);

    uint64_t clearCol = 0, whiteCol = 0, blackCol = 0, cyanCol = 0, greenCol = 0, grayCol = 0, redCol = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, colorCls, "clearColor", 0, 0, 0, 0, 0, &clearCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, colorCls, "whiteColor", 0, 0, 0, 0, 0, &whiteCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, colorCls, "blackColor", 0, 0, 0, 0, 0, &blackCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, colorCls, "systemCyanColor", 0, 0, 0, 0, 0, &cyanCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, colorCls, "systemGreenColor", 0, 0, 0, 0, 0, &greenCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, colorCls, "systemGrayColor", 0, 0, 0, 0, 0, &grayCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, colorCls, "systemRedColor", 0, 0, 0, 0, 0, &redCol, error));
    SB_CHECK(SBKeep(ops, keepAlive, clearCol, error));
    SB_CHECK(SBKeep(ops, keepAlive, whiteCol, error));
    SB_CHECK(SBKeep(ops, keepAlive, blackCol, error));
    SB_CHECK(SBKeep(ops, keepAlive, cyanCol, error));
    SB_CHECK(SBKeep(ops, keepAlive, greenCol, error));
    SB_CHECK(SBKeep(ops, keepAlive, grayCol, error));
    SB_CHECK(SBKeep(ops, keepAlive, redCol, error));

    uint64_t cardBg    = SBMakeAlphaColor(ops, blackCol, atofFn, keepAlive, "0.90", error);
    uint64_t iconBg    = SBMakeAlphaColor(ops, blackCol, atofFn, keepAlive, "0.88", error);
    uint64_t rowBgCol  = SBMakeAlphaColor(ops, grayCol,  atofFn, keepAlive, "0.24", error);
    uint64_t borderCol = SBMakeAlphaColor(ops, cyanCol,  atofFn, keepAlive, "0.75", error);
    uint64_t closeBg   = SBMakeAlphaColor(ops, redCol,   atofFn, keepAlive, "0.85", error);
    uint64_t presetBg  = SBMakeAlphaColor(ops, cyanCol,  atofFn, keepAlive, "0.24", error);
    SB_CHECK(cardBg && iconBg && rowBgCol && borderCol && closeBg && presetBg);

    gSB.greenColorVA = greenCol;
    gSB.mutedColorVA = grayCol;
    SB_CHECK((gSB.onStrVA  = SBMakeStr(ops, strCls, keepAlive, "● BẬT", error)) != 0);
    SB_CHECK((gSB.offStrVA = SBMakeStr(ops, strCls, keepAlive, "○ TẮT", error)) != 0);

    uint64_t fontTitle = 0, fontSmall = 0, fontTiny = 0;
    uint64_t sHead = SBMakeStr(ops, strCls, keepAlive, UIFontTextStyleHeadline.UTF8String, error);
    uint64_t sCap  = SBMakeStr(ops, strCls, keepAlive, UIFontTextStyleCaption1.UTF8String, error);
    uint64_t sCap2 = SBMakeStr(ops, strCls, keepAlive, UIFontTextStyleCaption2.UTF8String, error);
    SB_CHECK(ops->sendMsg(ops->ctx, fontCls, "preferredFontForTextStyle:", 1, sHead, 0, 0, 0, &fontTitle, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fontCls, "preferredFontForTextStyle:", 1, sCap,  0, 0, 0, &fontSmall, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fontCls, "preferredFontForTextStyle:", 1, sCap2, 0, 0, 0, &fontTiny, error));
    SB_CHECK(SBKeep(ops, keepAlive, fontTitle, error));
    SB_CHECK(SBKeep(ops, keepAlive, fontSmall, error));
    SB_CHECK(SBKeep(ops, keepAlive, fontTiny, error));

    CGFloat portW = gSB.portraitBounds.width;
    CGFloat portH = gSB.portraitBounds.height;
    CGFloat pxVals[4] = {44.0, portW - 44.0, 44.0, portW - 44.0};
    CGFloat pyVals[4] = {120.0, 120.0, portH * 0.45, portH * 0.45};
    for (int pi = 0; pi < 4; ++pi) {
        SB_CHECK((gSB.iconPosXVA[pi] = SBMakeNum(ops, fmt, strCls, keepAlive, numCache, pxVals[pi], error)) != 0);
        SB_CHECK((gSB.iconPosYVA[pi] = SBMakeNum(ops, fmt, strCls, keepAlive, numCache, pyVals[pi], error)) != 0);
    }

    // 4. Full-screen ESP Overlay UIWindow + UIImageView (clean Demo-identical UIWindow!)
    uint64_t overlayWin = 0, overlayIV = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &overlayWin, error) && overlayWin);
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &overlayWin, error) && overlayWin);
    SB_CHECK(SBKeep(ops, keepAlive, overlayWin, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetWindowLevel(ops, overlayWin, difftimeFn, 999998, error));

    SB_CHECK(ops->sendMsg(ops->ctx, ivCls, "new", 0, 0, 0, 0, 0, &overlayIV, error) && overlayIV);
    SB_CHECK(SBKeep(ops, keepAlive, overlayIV, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayIV, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayIV, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, overlayIV, fmt, strCls, keepAlive, numCache, portW * 0.5, portH * 0.5, portW, portH, error));
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "addSubview:", 1, overlayIV, 0, 0, 0, NULL, error));

    SB_LOG(@"[SB] 2/5 Đã tạo Overlay ESP nền trên SpringBoard");
    if (ops->phasePause) SB_CHECK(ops->phasePause(ops->ctx, @"astra-phase-1", error));

    // 5. 56x56 Floating Orb UIWindow (UIView card handles cornerRadius/border; SF Symbol avoids PNG upload!)
    SB_PROG(0.64f, @"Đang tạo Icon tròn nổi trên SpringBoard...");
    uint64_t iconWin = 0, iconCard = 0, iconIV = 0, iconBtn = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &iconWin, error) && iconWin);
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &iconWin, error) && iconWin);
    SB_CHECK(SBKeep(ops, keepAlive, iconWin, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "setUserInteractionEnabled:", 1, 1, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetWindowLevel(ops, iconWin, difftimeFn, 1000002, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, iconWin, fmt, strCls, keepAlive, numCache, 44.0, 120.0, 56.0, 56.0, error));

    SB_CHECK(ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &iconCard, error) && iconCard);
    SB_CHECK(ops->sendMsg(ops->ctx, iconCard, "setBackgroundColor:", 1, iconBg, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, iconCard, fmt, strCls, keepAlive, numCache, 28.0, 28.0, 56.0, 56.0, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, iconCard, fmt, strCls, keepAlive, numCache, 28.0, 1.6, borderCol, error));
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
    SB_CHECK(SBSetLayerBoundsAndPos(ops, iconIV, fmt, strCls, keepAlive, numCache, 28.0, 28.0, 50.0, 50.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconCard, "addSubview:", 1, iconIV, 0, 0, 0, NULL, error));

    uint64_t addObjSel = ops->sel(ops->ctx, "addObject:");
    SB_CHECK(addObjSel != 0);
    SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &iconBtn, error) && iconBtn);
    SB_CHECK(SBKeep(ops, keepAlive, iconBtn, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, iconBtn, fmt, strCls, keepAlive, numCache, 28.0, 28.0, 56.0, 56.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconBtn, "addTarget:action:forControlEvents:", 3,
                          eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconCard, "addSubview:", 1, iconBtn, 0, 0, 0, NULL, error));
    gSB.iconBtnVA = iconBtn;
    SB_LOG(@"[SB] 3/5 Đã dựng Icon tròn nổi & sự kiện chạm");

    // 6. Interactive Menu UIWindow + Card Container (356 x 334, fits Portrait & Landscape)
    SB_PROG(0.75f, @"Đang dựng bảng Menu điều khiển ESP & Cam Xa...");
    const double menuW = 356.0;
    const double menuH = 334.0;
    uint64_t menuWin = 0, menuCard = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, winCls, "alloc", 0, 0, 0, 0, 0, &menuWin, error) && menuWin);
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "initWithWindowScene:", 1, windowScene, 0, 0, 0, &menuWin, error) && menuWin);
    SB_CHECK(SBKeep(ops, keepAlive, menuWin, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "setBackgroundColor:", 1, clearCol, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "setUserInteractionEnabled:", 1, 1, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetWindowLevel(ops, menuWin, difftimeFn, 1000004, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, menuWin, fmt, strCls, keepAlive, numCache, portW * 0.5, portH * 0.5, menuW, menuH, error));

    SB_CHECK(ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &menuCard, error) && menuCard);
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "setBackgroundColor:", 1, cardBg, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, menuCard, fmt, strCls, keepAlive, numCache, menuW * 0.5, menuH * 0.5, menuW, menuH, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, menuCard, fmt, strCls, keepAlive, numCache, 20.0, 1.3, borderCol, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuWin, "addSubview:", 1, menuCard, 0, 0, 0, NULL, error));

    uint64_t titleLbl = 0, statusLbl = 0, closeBtn = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &titleLbl, error) && titleLbl);
    SB_CHECK(ops->sendMsg(ops->ctx, titleLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, "ASTRA HUD", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, titleLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error));
    if (fontTitle) ops->sendMsg(ops->ctx, titleLbl, "setFont:", 1, fontTitle, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, titleLbl, fmt, strCls, keepAlive, numCache, 76.0, 20.0, 124.0, 22.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, titleLbl, 0, 0, 0, NULL, error));

    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &statusLbl, error) && statusLbl);
    SB_CHECK(SBKeep(ops, keepAlive, statusLbl, error));
    SB_CHECK(ops->sendMsg(ops->ctx, statusLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, "Chờ Free Fire VN...", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, statusLbl, "setTextColor:", 1, cyanCol, 0, 0, 0, NULL, error));
    if (fontTiny) ops->sendMsg(ops->ctx, statusLbl, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, statusLbl, fmt, strCls, keepAlive, numCache, 148.0, 38.0, 268.0, 16.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, statusLbl, 0, 0, 0, NULL, error));

    SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &closeBtn, error) && closeBtn);
    SB_CHECK(SBKeep(ops, keepAlive, closeBtn, error));
    SB_CHECK(ops->sendMsg(ops->ctx, closeBtn, "setBackgroundColor:", 1, closeBg, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, closeBtn, "setTitle:forState:", 2, SBMakeStr(ops, strCls, 0, "Đóng", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, closeBtn, "setTitleColor:forState:", 2, whiteCol, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, closeBtn, fmt, strCls, keepAlive, numCache, menuW - 42.0, 24.0, 60.0, 26.0, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, closeBtn, fmt, strCls, keepAlive, numCache, 10.0, 0.0, 0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, closeBtn, "addTarget:action:forControlEvents:", 3,
                          eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, closeBtn, 0, 0, 0, NULL, error));
    gSB.closeBtnVA = closeBtn;

    // 7. 2x4 Toggle Grid (8 features — single UIButton container per cell)
    static const char *kRowLabels[8] = {
        "Bật ESP",
        "Đường Kẻ",
        "Khung 2D",
        "Thanh Máu",
        "Tên Player",
        "Khoảng Cách",
        "Xương",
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

        uint64_t rowBtn = 0, nameLbl = 0, badgeLbl = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &rowBtn, error) && rowBtn);
        SB_CHECK(SBKeep(ops, keepAlive, rowBtn, error));
        SB_CHECK(ops->sendMsg(ops->ctx, rowBtn, "setBackgroundColor:", 1, rowBgCol, 0, 0, 0, NULL, error));
        SB_CHECK(SBSetLayerBoundsAndPos(ops, rowBtn, fmt, strCls, keepAlive, numCache, cx, cy, 160.0, 34.0, error));
        SB_CHECK(SBSetViewCornerAndBorder(ops, rowBtn, fmt, strCls, keepAlive, numCache, 10.0, 0.0, 0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, rowBtn, "addTarget:action:forControlEvents:", 3,
                              eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, rowBtn, 0, 0, 0, NULL, error));
        gSB.toggleBtnVA[i] = rowBtn;

        SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &nameLbl, error) && nameLbl);
        SB_CHECK(ops->sendMsg(ops->ctx, nameLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, kRowLabels[i], error), 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, nameLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error));
        if (fontSmall) ops->sendMsg(ops->ctx, nameLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, nameLbl, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SB_CHECK(SBSetLayerBoundsAndPos(ops, nameLbl, fmt, strCls, keepAlive, numCache, 58.0, 17.0, 102.0, 20.0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, rowBtn, "addSubview:", 1, nameLbl, 0, 0, 0, NULL, error));

        SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &badgeLbl, error) && badgeLbl);
        SB_CHECK(SBKeep(ops, keepAlive, badgeLbl, error));
        ops->sendMsg(ops->ctx, badgeLbl, "setTextAlignment:", 1, 2, 0, 0, 0, NULL, error);
        SB_CHECK(ops->sendMsg(ops->ctx, badgeLbl, "setText:", 1, initVals[i] ? gSB.onStrVA : gSB.offStrVA, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, badgeLbl, "setTextColor:", 1, initVals[i] ? greenCol : grayCol, 0, 0, 0, NULL, error));
        if (fontTiny) ops->sendMsg(ops->ctx, badgeLbl, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
        ops->sendMsg(ops->ctx, badgeLbl, "setUserInteractionEnabled:", 1, 0, 0, 0, 0, NULL, error);
        SB_CHECK(SBSetLayerBoundsAndPos(ops, badgeLbl, fmt, strCls, keepAlive, numCache, 130.0, 17.0, 44.0, 18.0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, rowBtn, "addSubview:", 1, badgeLbl, 0, 0, 0, NULL, error));
        badgeLblVA[i] = badgeLbl;

        uint64_t sPtr = initVals[i] ? gSB.onStrVA : gSB.offStrVA;
        uint64_t cPtr = initVals[i] ? gSB.greenColorVA : gSB.mutedColorVA;
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeStrBase + i * 8, &sPtr, 8));
        SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeColorBase + i * 8, &cPtr, 8));

        if (i == 3 && ops->phasePause) {
            SB_CHECK(ops->phasePause(ops->ctx, @"astra-phase-2", error));
        }
    }

    // 8. FOV Slider row (Wide Cam 50..115)
    SB_PROG(0.84f, @"Đang tạo thanh kéo Cam Xa (FOV)...");
    uint64_t fovCard = 0, fovTitleLbl = 0, fovValLbl = 0, fovSlider = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, viewCls, "new", 0, 0, 0, 0, 0, &fovCard, error) && fovCard);
    SB_CHECK(ops->sendMsg(ops->ctx, fovCard, "setBackgroundColor:", 1, rowBgCol, 0, 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, fovCard, fmt, strCls, keepAlive, numCache, menuW * 0.5, 240.0, menuW - 28.0, 52.0, error));
    SB_CHECK(SBSetViewCornerAndBorder(ops, fovCard, fmt, strCls, keepAlive, numCache, 12.0, 0.0, 0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, fovCard, 0, 0, 0, NULL, error));

    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &fovTitleLbl, error) && fovTitleLbl);
    SB_CHECK(ops->sendMsg(ops->ctx, fovTitleLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, "Tầm Nhìn Cam Xa (50° - 115°)", error), 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovTitleLbl, "setTextColor:", 1, whiteCol, 0, 0, 0, NULL, error));
    if (fontSmall) ops->sendMsg(ops->ctx, fovTitleLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, fovTitleLbl, fmt, strCls, keepAlive, numCache, 114.0, 14.0, 206.0, 18.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, fovTitleLbl, 0, 0, 0, NULL, error));

    char fovInitBuf[32];
    snprintf(fovInitBuf, sizeof(fovInitBuf), "FOV: %.0f°", initialSettings.wideCamFOV);
    SB_CHECK(ops->sendMsg(ops->ctx, lblCls, "new", 0, 0, 0, 0, 0, &fovValLbl, error) && fovValLbl);
    SB_CHECK(SBKeep(ops, keepAlive, fovValLbl, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovValLbl, "setText:", 1, SBMakeStr(ops, strCls, 0, fovInitBuf, error), 0, 0, 0, NULL, error));
    ops->sendMsg(ops->ctx, fovValLbl, "setTextAlignment:", 1, 2, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, fovValLbl, "setTextColor:", 1, cyanCol, 0, 0, 0, NULL, error));
    if (fontSmall) ops->sendMsg(ops->ctx, fovValLbl, "setFont:", 1, fontSmall, 0, 0, 0, NULL, error);
    SB_CHECK(SBSetLayerBoundsAndPos(ops, fovValLbl, fmt, strCls, keepAlive, numCache, 276.0, 14.0, 84.0, 18.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, fovValLbl, 0, 0, 0, NULL, error));

    SB_CHECK(ops->sendMsg(ops->ctx, sliderCls, "new", 0, 0, 0, 0, 0, &fovSlider, error) && fovSlider);
    SB_CHECK(SBKeep(ops, keepAlive, fovSlider, error));
    ops->sendMsg(ops->ctx, fovSlider, "setMinimumTrackTintColor:", 1, cyanCol, 0, 0, 0, NULL, error);
    ops->sendMsg(ops->ctx, fovSlider, "setContinuous:", 1, 1, 0, 0, 0, NULL, error);
    SB_CHECK(ops->sendMsg(ops->ctx, fovSlider, "setValue:forKey:", 2,
                          SBMakeNum(ops, fmt, strCls, keepAlive, numCache, 50.0, error),
                          SBMakeStr(ops, strCls, 0, "minimumValue", error), 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovSlider, "setValue:forKey:", 2,
                          SBMakeNum(ops, fmt, strCls, keepAlive, numCache, 115.0, error),
                          SBMakeStr(ops, strCls, 0, "maximumValue", error), 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovSlider, "setValue:forKey:", 2,
                          SBMakeNum(ops, fmt, strCls, keepAlive, numCache, initialSettings.wideCamFOV, error),
                          SBMakeStr(ops, strCls, 0, "value", error), 0, 0, NULL, error));
    SB_CHECK(SBSetLayerBoundsAndPos(ops, fovSlider, fmt, strCls, keepAlive, numCache, (menuW - 28.0) * 0.5, 36.0, menuW - 52.0, 24.0, error));
    SB_CHECK(ops->sendMsg(ops->ctx, fovCard, "addSubview:", 1, fovSlider, 0, 0, 0, NULL, error));

    // 9. Bottom Strip: Icon corner presets & orientation override
    static const char *kPosTitles[4] = {"Trái Trên", "Phải Trên", "Trái Giữa", "Phải Giữa"};
    static const char *kOriTitles[3] = {"Tự Động", "Ngang Trái", "Ngang Phải"};
    for (int i = 0; i < 4; ++i) {
        uint64_t b = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &b, error) && b);
        SB_CHECK(SBKeep(ops, keepAlive, b, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setBackgroundColor:", 1, presetBg, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitle:forState:", 2, SBMakeStr(ops, strCls, 0, kPosTitles[i], error), 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitleColor:forState:", 2, whiteCol, 0, 0, 0, NULL, error));
        if (fontTiny) ops->sendMsg(ops->ctx, b, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
        SB_CHECK(SBSetLayerBoundsAndPos(ops, b, fmt, strCls, keepAlive, numCache, 55.0 + i * 82.0, 286.0, 76.0, 24.0, error));
        SB_CHECK(SBSetViewCornerAndBorder(ops, b, fmt, strCls, keepAlive, numCache, 8.0, 0.0, 0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "addTarget:action:forControlEvents:", 3,
                              eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, b, 0, 0, 0, NULL, error));
        gSB.posBtnVA[i] = b;
    }
    for (int i = 0; i < 3; ++i) {
        uint64_t b = 0;
        SB_CHECK(ops->sendMsg(ops->ctx, btnCls, "buttonWithType:", 1, (uint64_t)UIButtonTypeCustom, 0, 0, 0, &b, error) && b);
        SB_CHECK(SBKeep(ops, keepAlive, b, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setBackgroundColor:", 1, presetBg, 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitle:forState:", 2, SBMakeStr(ops, strCls, 0, kOriTitles[i], error), 0, 0, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "setTitleColor:forState:", 2, whiteCol, 0, 0, 0, NULL, error));
        if (fontTiny) ops->sendMsg(ops->ctx, b, "setFont:", 1, fontTiny, 0, 0, 0, NULL, error);
        SB_CHECK(SBSetLayerBoundsAndPos(ops, b, fmt, strCls, keepAlive, numCache, 69.0 + i * 109.0, 314.0, 102.0, 24.0, error));
        SB_CHECK(SBSetViewCornerAndBorder(ops, b, fmt, strCls, keepAlive, numCache, 8.0, 0.0, 0, error));
        SB_CHECK(ops->sendMsg(ops->ctx, b, "addTarget:action:forControlEvents:", 3,
                              eventQueue, addObjSel, (uint64_t)UIControlEventTouchUpInside, 0, NULL, error));
        SB_CHECK(ops->sendMsg(ops->ctx, menuCard, "addSubview:", 1, b, 0, 0, 0, NULL, error));
        gSB.oriBtnVA[i] = b;
    }

    SB_LOG(@"[SB] 4/5 Đã dựng Menu điều khiển trên SpringBoard");
    if (ops->phasePause) SB_CHECK(ops->phasePause(ops->ctx, @"astra-phase-3", error));

    // 10. Initialize shared control slots cleanly
    SB_PROG(0.92f, @"Đang gắn đồng bộ dữ liệu ESP 20Hz...");
    uint8_t bTrue = 1, bFalse = 0;
    const char *initStatusCStr = "Chờ Free Fire VN...";
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &bTrue, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconHidden, &bFalse, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &bFalse, 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconPosXNum, &gSB.iconPosXVA[0], 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconPosYNum, &gSB.iconPosYVA[0], 8));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlStatusCStr, initStatusCStr, strlen(initStatusCStr) + 1));
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlFovCStr, fovInitBuf, strlen(fovInitBuf) + 1));
    float initSliderFov = initialSettings.wideCamFOV;
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlSliderFOV, &initSliderFov, sizeof(float)));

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

    uint64_t iconLayer = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "layer", 0, 0, 0, 0, 0, &iconLayer, error) && iconLayer);
    SB_CHECK(SBKeep(ops, keepAlive, iconLayer, error));
    SB_CHECK(SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, iconLayer, gSB.ctrlVA + kSBCtrlIconPosXNum, gSB.kPX, error));
    SB_CHECK(SBAppendLayerKeyPathUpdater(ops, invCls, tickOps, keepAlive, iconLayer, gSB.ctrlVA + kSBCtrlIconPosYNum, gSB.kPY, error));

    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, eventQueue, "count", gSB.ctrlVA + kSBCtrlEventCount, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, eventQueue, "lastObject", gSB.ctrlVA + kSBCtrlLastEventBtn, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, fovSlider, "value", gSB.ctrlVA + kSBCtrlSliderFOV, error));
    SB_CHECK(SBAppendGetterToSlot(ops, invCls, tickOps, keepAlive, windowScene, "interfaceOrientation", gSB.ctrlVA + kSBCtrlDeviceOri, error));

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

    for (int i = 0; i < 8; ++i) {
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[i], "setText:",
                                       gSB.ctrlVA + kSBCtrlBadgeStrBase + (uint64_t)i * 8, 2, error));
        SB_CHECK(SBAppendSlotArgSetter(ops, invCls, tickOps, keepAlive, badgeLblVA[i], "setTextColor:",
                                       gSB.ctrlVA + kSBCtrlBadgeColorBase + (uint64_t)i * 8, 2, error));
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
    char timerRateBuf[16] = "0.05";
    SB_CHECK(FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlTempCStr, timerRateBuf, sizeof("0.05")));
    uint64_t rateArg = gSB.ctrlVA + kSBCtrlTempCStr;
    SB_CHECK(ops->callFn(ops->ctx, atofFn, 1, &rateArg, NULL, error));

    uint64_t timerObj = 0;
    SB_CHECK(ops->sendMsg(ops->ctx, timerCls, "scheduledTimerWithTimeInterval:invocation:repeats:",
                          2, masterInv, 1, 0, 0, &timerObj, error) && timerObj);
    SB_CHECK(SBKeep(ops, keepAlive, timerObj, error));

    // 13. Reveal overlay & floating icon ONLY after timer + synchronous tick verified clean!
    SB_CHECK(ops->sendMsg(ops->ctx, overlayWin, "setHidden:", 1, 0, 0, 0, 0, NULL, error));
    SB_CHECK(ops->sendMsg(ops->ctx, iconWin, "setHidden:", 1, 0, 0, 0, 0, NULL, error));
    SB_PROG(1.00f, @"Hoàn tất! Đang hiển thị Icon nổi trên màn hình.");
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

    if (progress) progress(0.32f, @"Đang kiểm tra giao diện UIKit nội bộ...");
    __block BOOL preflightOK = YES;
    __block NSString *preflightErr = nil;
    __block CGSize screenSz = CGSizeZero;
    void (^mainWork)(void) = ^{
        preflightOK = SBRunLocalUIKitPreflight(&screenSz, &preflightErr);
    };
    if ([NSThread isMainThread]) {
        mainWork();
    } else {
        dispatch_sync(dispatch_get_main_queue(), mainWork);
    }

    if (!preflightOK) {
        if (outError) *outError = preflightErr ?: @"UIKit preflight failed";
        return NO;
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
    gSB.iconPreset = SBIconPresetTopLeft;
    gSB.orientationMode = SBOrientationAuto;
    gSB.lastAppliedPreset = SBIconPresetTopLeft;
    gSB.lastObservedSliderFOV = ioSettings->wideCamFOV;
    gSB.lastDisplayedFOV = ioSettings->wideCamFOV;
    gSB.lastSyncedSettings = *ioSettings;
    gSB.hasSyncedSettings = YES;

    if (progress) progress(0.38f, @"Đang gắn vào pmap của SpringBoard...");
    NSString *attachErr = nil;
    if (!FFProcMemAttachHandle(@[@"SpringBoard"], &gSB.target, &attachErr)) {
        if (outError) *outError = attachErr ?: @"Không attach được pmap của SpringBoard";
        return NO;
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
        }, &rcErr);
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
    return YES;
}

void SBOverlaySetActive(BOOL active) {
    if (!gSB.started || !gSB.ctrlVA) return;
    uint8_t iconHide = active ? 0 : 1;
    uint8_t overlayHide = active ? 0 : 1;
    uint8_t menuHide = active ? (gSB.menuOpen ? 0 : 1) : 1;
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconHidden, &iconHide, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlOverlayHidden, &overlayHide, 1);
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &menuHide, 1);
    if (!active) {
        SBOverlayPushPNGFrame(nil);
    }
}

void SBOverlayPushPNGFrame(NSData *pngData) {
    if (!gSB.started || !gSB.ctrlVA) return;

    const void *srcBytes = NULL;
    size_t srcLen = 0;
    if (pngData && pngData.length > 0 && pngData.length <= kSBFrameCapacity) {
        srcBytes = pngData.bytes;
        srcLen = pngData.length;
    } else if (gSB.blankPngLen > 0) {
        srcBytes = gSB.blankPngBytes;
        srcLen = gSB.blankPngLen;
    }
    if (!srcBytes || srcLen == 0) return;

    int slot = gSB.writeSlot & 1;
    uint64_t dstVA = gSB.frameBytesVA[slot];
    if (!dstVA) return;

    if (FFProcMemWriteForTarget(&gSB.target, dstVA, srcBytes, srcLen)) {
        uint64_t lenVal = (uint64_t)srcLen;
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufLen, &lenVal, 8);
        FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlActiveBufPtr, &dstVA, 8);
        gSB.writeSlot = slot ^ 1;
    }
}

static NSInteger SBResolveEffectiveOrientation(SBOrientationMode mode, int64_t uiOri) {
    static NSInteger sLastKnownOri = 3; // Default LandscapeLeft for Free Fire
    if (mode == SBOrientationLandscapeLeft) return 3;
    if (mode == SBOrientationLandscapeRight) return 4;
    if (mode == SBOrientationPortrait) return 1;
    if (uiOri == 3 || uiOri == 4 || uiOri == 1) {
        sLastKnownOri = (NSInteger)uiOri;
    }
    return sLastKnownOri;
}

static void SBSyncAllBadges(const FFHUDSettings *s) {
    if (!s || !gSB.ctrlVA) return;
    BOOL vals[8] = {
        s->espEnabled, s->showLine, s->showBox, s->showHP,
        s->showName, s->showDistance, s->showSkeleton, s->wideCamEnabled,
    };
    uint64_t strs[8], cols[8];
    for (int i = 0; i < 8; ++i) {
        strs[i] = vals[i] ? gSB.onStrVA : gSB.offStrVA;
        cols[i] = vals[i] ? gSB.greenColorVA : gSB.mutedColorVA;
    }
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeStrBase, strs, sizeof(strs));
    FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlBadgeColorBase, cols, sizeof(cols));
}

void SBOverlayPollAndSync(FFHUDSettings *ioSettings,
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

    uint64_t evCount = 0;
    uint64_t lastBtn = 0;
    float sliderFOV = ioSettings->wideCamFOV;
    int64_t devOri = 0;

    FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlEventCount, &evCount, sizeof(evCount));
    FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlLastEventBtn, &lastBtn, sizeof(lastBtn));
    FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlSliderFOV, &sliderFOV, sizeof(sliderFOV));
    FFProcMemReadForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlDeviceOri, &devOri, sizeof(devOri));

    if (isfinite(sliderFOV) && sliderFOV >= 50.0f && sliderFOV <= 115.0f &&
        fabsf(sliderFOV - gSB.lastObservedSliderFOV) >= 0.4f) {
        gSB.lastObservedSliderFOV = sliderFOV;
        if (fabsf(ioSettings->wideCamFOV - sliderFOV) >= 0.4f) {
            ioSettings->wideCamFOV = sliderFOV;
            sliderChanged = YES;
        }
    }

    if (evCount > gSB.lastHandledEventCount && lastBtn != 0) {
        gSB.lastHandledEventCount = evCount;
        if (lastBtn == gSB.iconBtnVA) {
            gSB.menuOpen = !gSB.menuOpen;
            uint8_t mHide = gSB.menuOpen ? 0 : 1;
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &mHide, 1);
        } else if (lastBtn == gSB.closeBtnVA) {
            gSB.menuOpen = NO;
            uint8_t mHide = 1;
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlMenuHidden, &mHide, 1);
        } else {
            for (int i = 0; i < 8; ++i) {
                if (lastBtn == gSB.toggleBtnVA[i]) {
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
                    break;
                }
            }
            for (int i = 0; i < 4; ++i) {
                if (lastBtn == gSB.posBtnVA[i]) {
                    gSB.iconPreset = (SBIconPreset)i;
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

    if (gSB.iconPreset != gSB.lastAppliedPreset) {
        gSB.lastAppliedPreset = gSB.iconPreset;
        int idx = (int)gSB.iconPreset;
        if (idx >= 0 && idx < 4 && gSB.iconPosXVA[idx] && gSB.iconPosYVA[idx]) {
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconPosXNum, &gSB.iconPosXVA[idx], 8);
            FFProcMemWriteForTarget(&gSB.target, gSB.ctrlVA + kSBCtrlIconPosYNum, &gSB.iconPosYVA[idx], 8);
        }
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

    NSInteger effOri = SBResolveEffectiveOrientation(gSB.orientationMode, devOri);
    CGSize logicalSz = (effOri == 3 || effOri == 4)
        ? CGSizeMake(gSB.portraitBounds.height, gSB.portraitBounds.width)
        : gSB.portraitBounds;

    if (outState) {
        outState->isActive = YES;
        outState->menuOpen = gSB.menuOpen;
        outState->iconPreset = gSB.iconPreset;
        outState->orientationMode = gSB.orientationMode;
        outState->effectiveOrientation = effOri;
        outState->portraitBounds = gSB.portraitBounds;
        outState->logicalScreenSize = logicalSz;
        outState->sliderFOV = ioSettings->wideCamFOV;
        outState->sliderFOVChanged = sliderChanged;
        outState->settingsChanged = settingsChanged;
    }
}

void SBOverlayResetState(void) {
    if (gSB.started && gSB.ctrlVA) {
        SBOverlaySetActive(NO);
    }
    memset(&gSB, 0, sizeof(gSB));
    gSBLastStatusStr = nil;
}
