#import "hud_controller.h"
#import "ff_proc_mem.h"
#import "ff_dynamic_offsets.h"
#import "ff_scene_reader.h"
#import "hud_renderer.h"
#import "sb_overlay_bridge.h"

#import "krw.h"
#import "krw_private.h"
#import "demo_target.h"
#import "bulk_session_lease.h"
#import "rc_compat.h"
#import "remotecall.h"

#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <signal.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

static dispatch_queue_t gWorkQueue = nil;
static dispatch_source_t gTickTimer = nil;
static AVAudioEngine *gAudioEngine = nil;
static AVAudioPlayerNode *gAudioPlayer = nil;
static AVAudioPCMBuffer *gSilentBuffer = nil;

static FFHUDSettings gSettings;
static FFTargetProcessInfo gGameProc;
static FFGameOffsets gGameOffsets;
static HUDRenderTargetBuffer gRenderBuf;
static BOOL gRunning = NO;
static BOOL gPaused = NO;
static BOOL gLastFrameBlank = YES;
static uint64_t gLoopCounter = 0;
static uint64_t gLastGamePollTick = 0;
static BOOL gKRWReady = NO;
static BOOL gHasValidOffsets = NO;
static BOOL gHasMetadataOffsets = NO;
static int gMetaWaitCount = 0;
static pid_t gResolvedPID = -1;
static uint8_t gResolvedUUID[16] = {0};

static AstraStatusCallback gOnStatus = nil;
static AstraConfigSyncCallback gOnConfigSync = nil;
static AstraLogCallback gOnLog = nil;

static dispatch_source_t gSigTermSrc = nil;
static dispatch_source_t gSigIntSrc = nil;
static dispatch_source_t gSigHupSrc = nil;

static FFHUDSettings AstraToFFSettings(AstraHUDConfig c) {
    FFHUDSettings s = {
        .espEnabled = (BOOL)c.espEnabled,
        .showLine = (BOOL)c.showLine,
        .showBox = (BOOL)c.showBox,
        .showHP = (BOOL)c.showHP,
        .showName = (BOOL)c.showName,
        .showDistance = (BOOL)c.showDistance,
        .showSkeleton = (BOOL)c.showSkeleton,
        .wideCamEnabled = (BOOL)c.wideCamEnabled,
        .wideCamFOV = c.wideCamFOV,
    };
    return s;
}

static AstraHUDConfig AstraFromFFSettings(FFHUDSettings s) {
    AstraHUDConfig c = {
        .espEnabled = s.espEnabled != NO,
        .showLine = s.showLine != NO,
        .showBox = s.showBox != NO,
        .showHP = s.showHP != NO,
        .showName = s.showName != NO,
        .showDistance = s.showDistance != NO,
        .showSkeleton = s.showSkeleton != NO,
        .wideCamEnabled = s.wideCamEnabled != NO,
        .wideCamFOV = s.wideCamFOV,
    };
    return c;
}

static void AstraEmitLog(NSString *line) {
    if (!line) return;
    AstraLogCallback cb = gOnLog;
    if (cb) {
        dispatch_async(dispatch_get_main_queue(), ^{
            cb(line);
        });
    }
}

static void AstraEmitStatus(AstraPhase phase,
                            float progress,
                            NSString *status,
                            BOOL inMatch,
                            int32_t enemies,
                            float liveFOV,
                            NSString *offsetSource) {
    AstraStatusCallback cb = gOnStatus;
    if (cb) {
        dispatch_async(dispatch_get_main_queue(), ^{
            cb(phase, progress, status, inMatch, enemies, liveFOV, offsetSource);
        });
    }
}

#pragma mark - Silent Background Audio Keepalive

static void AstraStartAudioKeepalive(void) {
    if (gAudioEngine && gAudioEngine.isRunning) return;
    NSError *err = nil;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback
             withOptions:AVAudioSessionCategoryOptionMixWithOthers
                   error:&err];
    [session setActive:YES error:&err];

    if (!gAudioEngine) {
        gAudioEngine = [[AVAudioEngine alloc] init];
        gAudioPlayer = [[AVAudioPlayerNode alloc] init];
        [gAudioEngine attachNode:gAudioPlayer];

        AVAudioFormat *fmt = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100.0 channels:1];
        gSilentBuffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:44100];
        gSilentBuffer.frameLength = 44100;
        if (gSilentBuffer.floatChannelData && gSilentBuffer.floatChannelData[0]) {
            memset(gSilentBuffer.floatChannelData[0], 0, 44100 * sizeof(float));
        }
        [gAudioEngine connect:gAudioPlayer to:gAudioEngine.mainMixerNode format:fmt];
        gAudioEngine.mainMixerNode.outputVolume = 0.0f;
    }

    if ([gAudioEngine startAndReturnError:&err]) {
        [gAudioPlayer scheduleBuffer:gSilentBuffer
                              atTime:nil
                             options:AVAudioPlayerNodeBufferLoops
                   completionHandler:nil];
        [gAudioPlayer play];
        AstraEmitLog(@"[Audio] Keepalive nền đang hoạt động (MixWithOthers)");
    } else {
        AstraEmitLog([NSString stringWithFormat:@"[Audio] Keepalive warning: %@", err.localizedDescription ?: @"unknown"]);
    }
}

static void AstraStopAudioKeepalive(void) {
    if (gAudioPlayer) [gAudioPlayer stop];
    if (gAudioEngine) [gAudioEngine stop];
}

#pragma mark - Clean Termination Hooks

static void AstraCleanupAtExit(void) {
    if (krw_is_ready()) {
        krw_deinit();
    }
}

static void AstraInstallLifecycleGuards(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        atexit(AstraCleanupAtExit);
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationWillTerminateNotification
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *note) {
            AstraHUDShutdown();
        }];

        signal(SIGTERM, SIG_IGN);
        signal(SIGINT, SIG_IGN);
        signal(SIGHUP, SIG_IGN);

        dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
        gSigTermSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, q);
        dispatch_source_set_event_handler(gSigTermSrc, ^{ AstraHUDShutdown(); });
        dispatch_resume(gSigTermSrc);

        gSigIntSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGINT, 0, q);
        dispatch_source_set_event_handler(gSigIntSrc, ^{ AstraHUDShutdown(); });
        dispatch_resume(gSigIntSrc);

        gSigHupSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGHUP, 0, q);
        dispatch_source_set_event_handler(gSigHupSrc, ^{ AstraHUDShutdown(); });
        dispatch_resume(gSigHupSrc);
    });
}

#pragma mark - Frame & Telemetry Tick

static void AstraProcessOneTick(void) {
    if (!gRunning) return;
    gLoopCounter++;

    // 1. Poll SpringBoard menu events, orientation & push current state
    SBLiveHUDState sbState = {0};
    NSString *sbStatusLine = nil;
    if (gGameProc.pid > 1) {
        if (!gHasValidOffsets) {
            sbStatusLine = @"Đang dò offset động...";
        }
    } else {
        sbStatusLine = @"Chờ mở Free Fire VN...";
    }

    // Track last scene summary outside static loop
    static BOOL sLastInMatch = NO;
    static int32_t sLastEnemies = 0;
    static float sLastFOV = 60.0f;

    SBOverlayPollAndSync(&gSettings, sLastInMatch, sLastEnemies, sbStatusLine, &sbState);

    if ((sbState.settingsChanged || sbState.sliderFOVChanged) && gOnConfigSync) {
        AstraHUDConfig updated = AstraFromFFSettings(gSettings);
        AstraConfigSyncCallback syncCB = gOnConfigSync;
        dispatch_async(dispatch_get_main_queue(), ^{
            syncCB(updated);
        });
    }

    if (gPaused) {
        if (!gLastFrameBlank) {
            SBOverlayPushPNGFrame(nil);
            gLastFrameBlank = YES;
        }
        return;
    }

    // 2. Attach / re-attach to Free Fire VN when needed (every ~400ms if not yet attached, or waiting for metadata on cold start)
    BOOL needAttach = (gGameProc.pid <= 1) || !gHasValidOffsets || (!gHasMetadataOffsets && gMetaWaitCount < 25);
    if (needAttach && (gLoopCounter - gLastGamePollTick) >= 16) {
        gLastGamePollTick = gLoopCounter;
        FFTargetProcessInfo candidate = {0};
        NSString *attachErr = nil;
        NSArray<NSString *> *ffNames = @[@"FreeFireVN", @"FreeFire", @"freefireth", @"FreeFireMAX", @"FreeFireTH"];
        if (FFProcMemAttachByNames(ffNames, &candidate, &attachErr)) {
            if (candidate.pid != gResolvedPID) {
                FFProcMemInvalidateTarget();
                FFProcMemAttachByNames(ffNames, &candidate, NULL);
                gHasValidOffsets = NO;
                gHasMetadataOffsets = NO;
                gMetaWaitCount = 0;
                gResolvedPID = candidate.pid;
                AstraEmitLog([NSString stringWithFormat:@"[Game] Phát hiện Free Fire PID %d", (int)candidate.pid]);
            }
            NSString *modErr = nil;
            if (FFProcMemLocateGameModules(&candidate, &modErr)) {
                gGameProc = candidate;
                BOOL hasMeta = (candidate.globalMetadataAddr != 0);
                if (!hasMeta) gMetaWaitCount++;
                BOOL uuidChanged = !candidate.hasUUID || memcmp(gResolvedUUID, candidate.unityFrameworkUUID, 16) != 0;
                BOOL upgradedMeta = (!gHasMetadataOffsets && hasMeta);
                if (!gHasValidOffsets || uuidChanged || upgradedMeta) {
                    if (candidate.hasUUID) memcpy(gResolvedUUID, candidate.unityFrameworkUUID, 16);
                    NSString *offErr = nil;
                    FFPopulateBaselineOffsets(&gGameOffsets);
                    if (FFResolveDynamicOffsets(&gGameProc, &gGameOffsets, ^(NSString *line) {
                        AstraEmitLog(line);
                    }, &offErr)) {
                        gHasValidOffsets = YES;
                        if (hasMeta || gGameOffsets.fromDynamicResolver) {
                            gHasMetadataOffsets = YES;
                        }
                        AstraEmitLog([NSString stringWithFormat:@"[Offsets] Sẵn sàng (%@)",
                                      gGameOffsets.resolvedSourceSummary ?: @"Dynamic"]);
                    }
                }
            } else {
                gGameProc = candidate;
            }
        } else {
            if (gGameProc.pid > 1) {
                AstraEmitLog(@"[Game] Free Fire VN đã thoát — chờ mở lại...");
            }
            memset(&gGameProc, 0, sizeof(gGameProc));
            gHasValidOffsets = NO;
            gHasMetadataOffsets = NO;
            gMetaWaitCount = 0;
            gResolvedPID = -1;
            sLastInMatch = NO;
            sLastEnemies = 0;
        }
    }

    // 3. Read scene & update overlay if attached and modules resolved
    BOOL didDraw = NO;
    if (gGameProc.pid > 1 && gHasValidOffsets && (gSettings.espEnabled || gSettings.wideCamEnabled)) {
        FFSceneSnapshot scene = {0};
        if (FFSceneReadFrame(&gGameProc, &gGameOffsets, &gSettings, sbState.logicalScreenSize, &scene)) {
            sLastInMatch = scene.inMatch;
            sLastEnemies = scene.playerCount;
            if (scene.currentFOV > 10.0f) sLastFOV = scene.currentFOV;

            if (gSettings.espEnabled && scene.inMatch && scene.playerCount > 0) {
                CGFloat renderScale = (sbState.portraitBounds.width > 500.0) ? 1.25 : 1.5;
                if (HUDRendererPrepareBuffer(&gRenderBuf, sbState.portraitBounds, renderScale)) {
                    BOOL hasDrawable = NO;
                    HUDRendererRenderScene(&gRenderBuf, &scene, &gSettings, sbState.effectiveOrientation, &hasDrawable);
                    if (hasDrawable) {
                        NSData *png = HUDRendererEncodePNG(&gRenderBuf);
                        if (png.length > 0) {
                            SBOverlayPushPNGFrame(png);
                            gLastFrameBlank = NO;
                            didDraw = YES;
                        }
                    }
                }
            }
        } else {
            // Game may have exited or transitioned scenes; probe attachment on next check
            sLastInMatch = NO;
            sLastEnemies = 0;
            if ((gLoopCounter - gLastGamePollTick) >= 30) {
                gLastGamePollTick = gLoopCounter;
                FFTargetProcessInfo verify = {0};
                if (!FFProcMemAttachByNames(@[@"FreeFireVN", @"FreeFire", @"freefireth", @"FreeFireMAX", @"FreeFireTH"], &verify, NULL) ||
                    verify.pid != gGameProc.pid) {
                    memset(&gGameProc, 0, sizeof(gGameProc));
                    gHasValidOffsets = NO;
                    gHasMetadataOffsets = NO;
                    gMetaWaitCount = 0;
                    gResolvedPID = -1;
                }
            }
        }
    } else if (gGameProc.pid > 1 && gHasValidOffsets) {
        sLastInMatch = NO;
        sLastEnemies = 0;
    }

    if (!didDraw && !gLastFrameBlank) {
        SBOverlayPushPNGFrame(nil);
        gLastFrameBlank = YES;
    }

    // 4. Periodically update SwiftUI status card (~every 400ms)
    if ((gLoopCounter % 12) == 0) {
        NSString *statusMsg = nil;
        if (gGameProc.pid <= 1) {
            statusMsg = @"Menu nổi đã bật • Hãy mở Free Fire VN";
        } else if (!gHasValidOffsets) {
            statusMsg = [NSString stringWithFormat:@"Đã gắn PID %d • Đang giải mã metadata...", (int)gGameProc.pid];
        } else if (sLastInMatch) {
            statusMsg = [NSString stringWithFormat:@"Trong trận (PID %d) • %d mục tiêu", (int)gGameProc.pid, (int)sLastEnemies];
        } else {
            statusMsg = [NSString stringWithFormat:@"Đã gắn PID %d • Sẵn sàng ngoài sảnh", (int)gGameProc.pid];
        }
        NSString *offMode = gHasValidOffsets
            ? (gGameOffsets.resolvedSourceSummary ?: (gGameOffsets.fromDynamicResolver ? @"Động" : @"Baseline"))
            : @"Chưa dò";
        AstraEmitStatus(AstraPhaseRunning, 1.0f, statusMsg, sLastInMatch, sLastEnemies, sLastFOV, offMode);
    }
}

#pragma mark - Public API

void AstraHUDLaunch(AstraHUDConfig initialConfig,
                    AstraStatusCallback onStatus,
                    AstraConfigSyncCallback onConfigSync,
                    AstraLogCallback onLog) {
    AstraInstallLifecycleGuards();

    gOnStatus = [onStatus copy];
    gOnConfigSync = [onConfigSync copy];
    gOnLog = [onLog copy];
    gSettings = AstraToFFSettings(initialConfig);

    if (!gWorkQueue) {
        gWorkQueue = dispatch_queue_create("com.astra.hud.worker", DISPATCH_QUEUE_SERIAL);
    }

    dispatch_async(gWorkQueue, ^{
        if (gRunning) {
            gPaused = NO;
            SBOverlaySetActive(YES);
            AstraStartAudioKeepalive();
            AstraEmitStatus(AstraPhaseRunning, 1.0f, @"Menu nổi đã hiển thị lại", NO, 0, gSettings.wideCamFOV, @"Sẵn sàng");
            return;
        }

        AstraEmitStatus(AstraPhaseInitializing, 0.06f, @"Đang khởi tạo KRW...", NO, 0, gSettings.wideCamFOV, @"Đang chờ");

        if (!gKRWReady) {
            AstraEmitLog(@"[KRW] Bắt đầu khởi tạo kernel R/W...");
            int kr = krw_init(^(NSString *line) {
                AstraEmitLog(line);
            });
            if (kr != KRWStatusOK || !krw_is_ready()) {
                NSString *err = krw_last_error() ?: @"krw_init thất bại";
                AstraEmitLog([NSString stringWithFormat:@"[KRW] Lỗi: %@", err]);
                AstraEmitStatus(AstraPhaseFailed, 0.0f, err, NO, 0, gSettings.wideCamFOV, @"Lỗi KRW");
                return;
            }
            gKRWReady = YES;
            AstraEmitLog(@"[KRW] Khởi tạo thành công");
        }

        AstraEmitStatus(AstraPhaseInitializing, 0.18f, @"Đang giải mã Kernel Layout & KASLR...", NO, 0, gSettings.wideCamFOV, @"Đang chờ");
        NSString *targetErr = nil;
        if (!RCDemoResolveTarget(&targetErr)) {
            NSString *msg = targetErr ?: @"Không resolve được kernel target";
            AstraEmitLog([NSString stringWithFormat:@"[Target] Lỗi: %@", msg]);
            if (krw_is_ready()) krw_deinit();
            gKRWReady = NO;
            AstraEmitStatus(AstraPhaseFailed, 0.0f, msg, NO, 0, gSettings.wideCamFOV, @"Lỗi Layout");
            return;
        }
        AstraEmitLog([NSString stringWithFormat:@"[Target] %@", AstraHUDDeviceLabel()]);

        AstraEmitStatus(AstraPhaseInitializing, 0.26f, @"Đang xác thực page-table (PMAP)...", NO, 0, gSettings.wideCamFOV, @"Đang chờ");
        NSString *pmErr = nil;
        if (!FFProcMemInit(&pmErr)) {
            NSString *msg = pmErr ?: @"FFProcMemInit thất bại";
            AstraEmitLog([NSString stringWithFormat:@"[PMAP] Lỗi: %@", msg]);
            if (krw_is_ready()) krw_deinit();
            gKRWReady = NO;
            AstraEmitStatus(AstraPhaseFailed, 0.0f, msg, NO, 0, gSettings.wideCamFOV, @"Lỗi PMAP");
            return;
        }
        AstraEmitLog(@"[PMAP] Đã xác thực page-table & aperture");

        AstraEmitStatus(AstraPhasePreparingSB, 0.32f, @"Đang chuẩn bị Icon Nổi & Menu trên SpringBoard...", NO, 0, gSettings.wideCamFOV, @"Chờ Game");

        NSString *sbErr = nil;
        if (!SBOverlayStart(&gSettings, ^(float pct, NSString *stage) {
            AstraEmitStatus(AstraPhasePreparingSB, pct, stage, NO, 0, gSettings.wideCamFOV, @"Chờ Game");
        }, ^(NSString *line) {
            AstraEmitLog(line);
        }, &sbErr)) {
            NSString *msg = sbErr ?: @"Không tạo được overlay trên SpringBoard";
            AstraEmitLog([NSString stringWithFormat:@"[SB] Lỗi: %@", msg]);
            FFProcMemInvalidateTarget();
            if (krw_is_ready()) krw_deinit();
            gKRWReady = NO;
            AstraEmitLog(@"[KRW] Đã đóng phiên sạch sau khi dừng khởi chạy");
            AstraEmitStatus(AstraPhaseFailed, 0.0f, msg, NO, 0, gSettings.wideCamFOV, @"Lỗi SpringBoard");
            return;
        }

        AstraStartAudioKeepalive();

        gRunning = YES;
        gPaused = NO;
        gLastFrameBlank = YES;
        gLoopCounter = 0;
        gLastGamePollTick = 0;

        AstraEmitStatus(AstraPhaseRunning, 1.0f, @"Icon nổi đã bật • Vào Free Fire VN để sử dụng", NO, 0, gSettings.wideCamFOV, @"Chờ Game");

        if (gTickTimer) {
            dispatch_source_cancel(gTickTimer);
            gTickTimer = nil;
        }
        gTickTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gWorkQueue);
        uint64_t intervalNs = 25 * NSEC_PER_MSEC; // 40 Hz (smooth drag + responsive ESP)
        dispatch_source_set_timer(gTickTimer, dispatch_time(DISPATCH_TIME_NOW, intervalNs), intervalNs, 4 * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(gTickTimer, ^{
            AstraProcessOneTick();
        });
        dispatch_resume(gTickTimer);
    });
}

void AstraHUDUpdateConfig(AstraHUDConfig config) {
    if (!gWorkQueue) {
        gSettings = AstraToFFSettings(config);
        return;
    }
    dispatch_async(gWorkQueue, ^{
        gSettings = AstraToFFSettings(config);
    });
}

void AstraHUDSetFloatingVisible(BOOL visible) {
    if (!gWorkQueue) return;
    dispatch_async(gWorkQueue, ^{
        gPaused = !visible;
        SBOverlaySetActive(visible);
        if (visible) {
            AstraStartAudioKeepalive();
            AstraEmitStatus(AstraPhaseRunning, 1.0f, @"Menu nổi đã bật", NO, 0, gSettings.wideCamFOV, @"Sẵn sàng");
        } else {
            SBOverlayPushPNGFrame(nil);
            gLastFrameBlank = YES;
            AstraEmitStatus(AstraPhasePaused, 1.0f, @"Đã ẩn menu nổi", NO, 0, gSettings.wideCamFOV, @"Tạm ẩn");
        }
    });
}

void AstraHUDShutdown(void) {
    gRunning = NO;
    gPaused = YES;
    if (gTickTimer) {
        dispatch_source_cancel(gTickTimer);
        gTickTimer = nil;
    }
    AstraStopAudioKeepalive();
    SBOverlayResetState();
    HUDRendererDestroyBuffer(&gRenderBuf);
    FFProcMemInvalidateTarget();
    memset(&gGameProc, 0, sizeof(gGameProc));
    gHasValidOffsets = NO;
    gHasMetadataOffsets = NO;
    gMetaWaitCount = 0;
    gResolvedPID = -1;
    if (krw_is_ready()) {
        krw_deinit();
    }
    gKRWReady = NO;
    AstraEmitStatus(AstraPhaseIdle, 0.0f, @"Đã dừng an toàn", NO, 0, gSettings.wideCamFOV, @"Chưa chạy");
}

void AstraHUDTriggerRespring(void (^onDone)(BOOL ok, NSString *message)) {
    dispatch_queue_t q = gWorkQueue ?: dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    dispatch_async(q, ^{
        AstraEmitLog(@"[AstraHUD] Đang dọn dẹp trước khi Respring...");
        gRunning = NO;
        if (gTickTimer) {
            dispatch_source_cancel(gTickTimer);
            gTickTimer = nil;
        }
        AstraStopAudioKeepalive();
        SBOverlayResetState();

        BOOL ok = NO;
        NSString *msg = nil;
        RCDemoTarget tgt = RCDemoCurrentTarget();
        if (tgt == RCDemoTargetLegacy && rc_compat_init()) {
            const BOOL useSocket = krw_uses_socket_carrier();
            NSString *bulkErr = nil;
            if (useSocket || (RCBulkSessionAdmit(&bulkErr) && RCBulkSessionBegin(&bulkErr))) {
                int rc = rc_respring(^BOOL {
                    if (!useSocket) RCBulkSessionEnd(NULL);
                    if (krw_is_ready()) krw_deinit();
                    gKRWReady = NO;
                    return YES;
                });
                if (rc != 0 && !useSocket) RCBulkSessionEnd(NULL);
                ok = (rc == 0);
                msg = ok ? @"Đang Respring SpringBoard..." : @"Respring thất bại trên Legacy";
            } else {
                msg = bulkErr ?: @"Bulk session lỗi khi Respring";
            }
        } else {
            // Safely release KRW cleanly without risky exit hook on Duo
            if (krw_is_ready()) krw_deinit();
            gKRWReady = NO;
            ok = YES;
            msg = @"Đã đóng phiên sạch. Vào Cài đặt hoặc mở lại AstraHUD để khởi chạy mới.";
        }

        if (onDone) {
            dispatch_async(dispatch_get_main_queue(), ^{
                onDone(ok, msg ?: @"");
            });
        }
    });
}

NSString *AstraHUDDeviceLabel(void) {
    if (!krw_is_ready()) return @"Chưa khởi tạo KRW";
    RCDemoTarget tgt = RCDemoCurrentTarget();
    KRWInfo info = krw_info();
    NSString *bits = (tgt == RCDemoTargetDuo) ? @"42-bit Duo" :
                     (tgt == RCDemoTargetLegacy ? @"39-bit Legacy" : @"Unsupported");
    return [NSString stringWithFormat:@"%@ • Slide 0x%llx", bits, info.kernelSlide];
}
