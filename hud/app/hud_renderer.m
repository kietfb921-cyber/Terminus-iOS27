#import "hud_renderer.h"
#import <math.h>
#import <stdio.h>
#import <string.h>

static inline BOOL HUDIsPointPlausible(CGPoint pt) {
    return isfinite(pt.x) && isfinite(pt.y) && fabs(pt.x) < 6000.0 && fabs(pt.y) < 6000.0;
}

static inline BOOL HUDRectContainsPoint(CGRect r, CGPoint p) {
    return p.x >= CGRectGetMinX(r) && p.x <= CGRectGetMaxX(r) &&
           p.y >= CGRectGetMinY(r) && p.y <= CGRectGetMaxY(r);
}

static inline CGFloat HUDSnapPx(CGFloat v, CGFloat scale) {
    return (scale > 0.5) ? (round(v * scale) / scale) : round(v);
}

static CGRect HUDSnapRectPx(CGRect r, CGFloat scale) {
    CGFloat x0 = HUDSnapPx(CGRectGetMinX(r), scale);
    CGFloat y0 = HUDSnapPx(CGRectGetMinY(r), scale);
    CGFloat x1 = HUDSnapPx(CGRectGetMaxX(r), scale);
    CGFloat y1 = HUDSnapPx(CGRectGetMaxY(r), scale);
    CGFloat minStep = (scale > 0.5) ? (1.0 / scale) : 1.0;
    return CGRectMake(x0, y0, fmax(minStep, x1 - x0), fmax(minStep, y1 - y0));
}

static BOOL HUDClipSegmentToRect(CGPoint *ioA, CGPoint *ioB, CGRect rect) {
    if (!ioA || !ioB) return NO;
    double x0 = ioA->x, y0 = ioA->y;
    double x1 = ioB->x, y1 = ioB->y;
    if (!isfinite(x0) || !isfinite(y0) || !isfinite(x1) || !isfinite(y1)) return NO;
    double xmin = CGRectGetMinX(rect), xmax = CGRectGetMaxX(rect);
    double ymin = CGRectGetMinY(rect), ymax = CGRectGetMaxY(rect);
    double dx = x1 - x0, dy = y1 - y0;
    double t0 = 0.0, t1 = 1.0;
    const double p[4] = {-dx, dx, -dy, dy};
    const double q[4] = {x0 - xmin, xmax - x0, y0 - ymin, ymax - y0};
    for (int i = 0; i < 4; ++i) {
        if (fabs(p[i]) < 1e-9) {
            if (q[i] < 0.0) return NO;
        } else {
            double r = q[i] / p[i];
            if (p[i] < 0.0) {
                if (r > t1) return NO;
                if (r > t0) t0 = r;
            } else {
                if (r < t0) return NO;
                if (r < t1) t1 = r;
            }
        }
    }
    if (t1 < t0) return NO;
    ioA->x = x0 + t0 * dx;
    ioA->y = y0 + t0 * dy;
    ioB->x = x0 + t1 * dx;
    ioB->y = y0 + t1 * dy;
    return YES;
}

static int32_t HUDSelectHealthBand(float pct) {
    if (pct > 0.75f) return 0; // Green
    if (pct >= 0.50f) return 1; // Orange
    if (pct >= 0.25f) return 2; // Yellow
    return 3;                   // Red
}

typedef struct {
    int sceneIdx;
    float sortKey;
    CGRect box;
    BOOL boxInView;
    BOOL hasTracer;
    CGPoint tracerP0;
    CGPoint tracerP1;
} HUDCandEnemy;

void HUDBuildVectorFrame(const FFSceneSnapshot *scene,
                         const FFHUDSettings *settings,
                         CGSize portraitPts,
                         CGFloat screenScale,
                         NSInteger uiOrientation,
                         HUDVectorFrame *outFrame) {
    if (!outFrame) return;
    memset(outFrame, 0, sizeof(*outFrame));

    CGFloat portW = (portraitPts.width > 1.0) ? portraitPts.width : 390.0;
    CGFloat portH = (portraitPts.height > 1.0) ? portraitPts.height : 844.0;
    if (screenScale < 1.0) screenScale = 3.0;
    BOOL isLand = (uiOrientation == 3 || uiOrientation == 4);
    CGFloat logicalW = isLand ? portH : portW;
    CGFloat logicalH = isLand ? portW : portH;

    outFrame->uiOrientation = uiOrientation;
    outFrame->logicalSize = CGSizeMake(logicalW, logicalH);
    outFrame->screenScale = screenScale;

    BOOL aimOrSilentActive = (settings && (settings->aimEnabled || settings->silentAimEnabled));
    BOOL drawFovCircle = (aimOrSilentActive && settings->showAimFov);
    if (!settings || (!settings->espEnabled && !drawFovCircle) || !scene || !scene->inMatch) {
        return;
    }

    if (drawFovCircle) {
        CGFloat radius = fmax(40.0, fmin(260.0, (CGFloat)settings->aimFovRadius));
        outFrame->showFov = YES;
        outFrame->fovLocked = (scene->aimLocked || scene->silentAimLocked);
        outFrame->fovRadius = radius;
        outFrame->fovFrame = HUDSnapRectPx(CGRectMake(logicalW * 0.5 - radius,
                                                       logicalH * 0.5 - radius,
                                                       radius * 2.0,
                                                       radius * 2.0),
                                            screenScale);
        outFrame->hasDrawable = YES;
    }

    if (!settings->espEnabled) {
        return;
    }

    int32_t displayTotal = scene->totalEnemyCount > 0 ? scene->totalEnemyCount : scene->playerCount;
    if (displayTotal > 0) {
        outFrame->showHeader = YES;
        outFrame->totalEnemies = displayTotal;
        outFrame->headerPos = CGPointMake(HUDSnapPx(logicalW * 0.5, screenScale),
                                          HUDSnapPx(44.0, screenScale));
        snprintf(outFrame->headerText, sizeof(outFrame->headerText), "Enemies: %d", (int)displayTotal);
        outFrame->hasDrawable = YES;
    }

    outFrame->showBoxesGroup   = settings->showBox;
    outFrame->showHPGroup      = settings->showHP;
    outFrame->showNamesGroup   = settings->showName;
    outFrame->showDistsGroup   = settings->showDistance;
    outFrame->showTracersGroup = settings->showLine;
    outFrame->showSkelGroup    = settings->showSkeleton;

    CGPoint topCenter = CGPointMake(logicalW * 0.5, 0.0);
    CGRect screenRect = CGRectMake(0.0, 0.0, logicalW, logicalH);
    CGRect boxCenterSafe = CGRectInset(screenRect, -4.0, -4.0); // overridden per box below for close foreground actors

    HUDCandEnemy cands[FF_MAX_PLAYERS];
    int candCount = 0;

    for (int i = 0; i < scene->playerCount && i < FF_MAX_PLAYERS; ++i) {
        const FFPlayerSnapshot *p = &scene->players[i];
        if (p->isDead || p->isTeammate) continue;

        CGRect box = p->box2D;
        BOOL hasBox = p->hasBox2D &&
                      isfinite(box.origin.x) && isfinite(box.origin.y) &&
                      isfinite(box.size.width) && isfinite(box.size.height) &&
                      box.size.width >= 2.0 && box.size.height >= 4.0 &&
                      box.size.width < 2400.0 && box.size.height < 2600.0;
        if (!hasBox && (p->hasHead || p->hasRoot)) {
            CGPoint anchor = p->hasHead ? p->headScreen : p->rootScreen;
            if (!HUDIsPointPlausible(anchor)) continue;
            CGFloat estH = fmax(16.0, fmin(420.0, 260.0 / fmax(0.8, (double)p->distanceMeters)));
            CGFloat estW = estH * 0.54;
            box = CGRectMake(anchor.x - estW * 0.5,
                             p->hasHead ? anchor.y : (anchor.y - estH),
                             estW,
                             estH);
            hasBox = YES;
        }
        if (!hasBox) continue;

        CGPoint boxCenter = CGPointMake(CGRectGetMidX(box), CGRectGetMidY(box));
        CGRect perBoxCenterSafe = CGRectInset(screenRect,
                                              -fmax(16.0, CGRectGetWidth(box) * 0.55),
                                              -fmax(16.0, CGRectGetHeight(box) * 0.55));
        (void)boxCenterSafe;
        BOOL boxInView = CGRectIntersectsRect(box, screenRect) &&
                         HUDRectContainsPoint(perBoxCenterSafe, boxCenter);
        if (!boxInView) continue;

        BOOL hasTracer = NO;
        CGPoint tp0 = CGPointZero, tp1 = CGPointZero;
        if (settings->showLine) {
            CGPoint targetTop = CGPointMake(CGRectGetMidX(box), CGRectGetMinY(box));
            if (HUDIsPointPlausible(targetTop)) {
                tp0 = topCenter;
                tp1 = targetTop;
                if (HUDClipSegmentToRect(&tp0, &tp1, screenRect)) {
                    double tdx = tp1.x - tp0.x, tdy = tp1.y - tp0.y;
                    if ((tdx * tdx + tdy * tdy) >= 4.0) {
                        hasTracer = YES;
                    }
                }
            }
        }

        HUDCandEnemy c;
        c.sceneIdx = i;
        c.box = box;
        c.boxInView = boxInView;
        c.hasTracer = hasTracer;
        c.tracerP0 = tp0;
        c.tracerP1 = tp1;
        // Prioritize on-screen enemies sorted closest-first; off-screen tracers sort after on-screen actors
        c.sortKey = (boxInView ? 0.0f : 10000.0f) + p->distanceMeters;
        cands[candCount++] = c;
    }

    // Insertion sort by sortKey ascending (N <= 64)
    for (int i = 1; i < candCount; ++i) {
        HUDCandEnemy key = cands[i];
        int j = i - 1;
        while (j >= 0 && cands[j].sortKey > key.sortKey) {
            cands[j + 1] = cands[j];
            j--;
        }
        cands[j + 1] = key;
    }

    typedef struct {
        FFBoneSlot slots[6];
        size_t count;
    } HUDBoneChain;

    static const HUDBoneChain kBoneChains[] = {
        {{FFBoneHead, FFBoneNeck, FFBoneSpine, FFBoneHips}, 4},
        {{FFBoneNeck, FFBoneLeftUpperArm, FFBoneLeftForeArm, FFBoneLeftHand}, 4},
        {{FFBoneNeck, FFBoneRightUpperArm, FFBoneRightForeArm, FFBoneRightHand}, 4},
        {{FFBoneHips, FFBoneLeftThigh, FFBoneLeftKnee, FFBoneLeftFoot}, 4},
        {{FFBoneHips, FFBoneRightThigh, FFBoneRightKnee, FFBoneRightFoot}, 4},
    };
    static const size_t kBoneChainCount = sizeof(kBoneChains) / sizeof(kBoneChains[0]);

    int outIdx = 0;
    for (int ci = 0; ci < candCount && outIdx < HUD_MAX_ESP_ENEMIES; ++ci) {
        const HUDCandEnemy *c = &cands[ci];
        const FFPlayerSnapshot *p = &scene->players[c->sceneIdx];
        HUDVectorEnemy *dst = &outFrame->enemies[outIdx];
        memset(dst, 0, sizeof(*dst));
        dst->playerPtr = p->playerPtr;
        dst->showBox = c->boxInView;
        outFrame->hasDrawable = YES;

        if (c->boxInView) {
            CGRect snappedBox = HUDSnapRectPx(c->box, screenScale);
            CGFloat boxW = CGRectGetWidth(snappedBox);
            CGFloat boxH = CGRectGetHeight(snappedBox);
            dst->boxInnerFrame = snappedBox;
            dst->boxOuterFrame = HUDSnapRectPx(CGRectInset(snappedBox, -1.0, -1.0), screenScale);

            int32_t maxHp = p->maxHp > 0 ? p->maxHp : 200;
            float pct = (float)p->hp / (float)maxHp;
            if (pct < 0.0f) pct = 0.0f;
            if (pct > 1.0f) pct = 1.0f;

            CGFloat barW = 3.0;
            CGFloat barGap = 4.0;
            CGFloat barH = fmax(10.0, boxH);
            CGFloat barX = HUDSnapPx(CGRectGetMinX(snappedBox) - barGap - barW, screenScale);
            CGFloat barY = CGRectGetMinY(snappedBox);
            dst->hpTrackFrame = HUDSnapRectPx(CGRectMake(barX, barY, barW, barH), screenScale);
            CGFloat fillH = fmax(0.0, (barH - 1.0) * pct);
            dst->hpFillFrame = (fillH >= 0.5)
                ? HUDSnapRectPx(CGRectMake(barX + 0.5, barY + barH - 0.5 - fillH, barW - 1.0, fillH), screenScale)
                : CGRectZero;
            dst->hpBand = HUDSelectHealthBand(pct);

            CGFloat midX = HUDSnapPx(CGRectGetMidX(snappedBox), screenScale);
            dst->namePos = CGPointMake(midX, HUDSnapPx(CGRectGetMinY(snappedBox) - 9.5, screenScale));
            dst->distPos = CGPointMake(midX, HUDSnapPx(CGRectGetMaxY(snappedBox) + 9.0, screenScale));

            const char *nm = (p->name[0] != '\0') ? p->name : "Player";
            strlcpy(dst->name, nm, sizeof(dst->name));
            dst->distMetersRounded = (int32_t)lroundf(fmaxf(0.0f, p->distanceMeters));
            snprintf(dst->distStr, sizeof(dst->distStr), "%dm", (int)dst->distMetersRounded);

            if (settings->showSkeleton && outFrame->skelSegCount < HUD_MAX_SKEL_SEGS) {
                CGRect skelFence = CGRectInset(snappedBox, -(boxW * 0.70 + 10.0), -(boxH * 0.28 + 10.0));
                double maxSegLen = fmax(42.0, boxH * 1.15);
                for (size_t ch = 0; ch < kBoneChainCount && outFrame->skelSegCount < HUD_MAX_SKEL_SEGS; ++ch) {
                    const HUDBoneChain *chain = &kBoneChains[ch];
                    const FFBonePoint *prevPt = NULL;
                    for (size_t k = 0; k < chain->count && outFrame->skelSegCount < HUD_MAX_SKEL_SEGS; ++k) {
                        FFBoneSlot slotIdx = chain->slots[k];
                        const FFBonePoint *curPt = &p->bones[slotIdx];
                        if (!curPt->valid || !HUDIsPointPlausible(curPt->screenPos) ||
                            !HUDRectContainsPoint(skelFence, curPt->screenPos)) {
                            // Fallback shoulder bridge if UpperArm is absent
                            if (slotIdx == FFBoneLeftUpperArm && p->bones[FFBoneLeftShoulder].valid &&
                                HUDIsPointPlausible(p->bones[FFBoneLeftShoulder].screenPos) &&
                                HUDRectContainsPoint(skelFence, p->bones[FFBoneLeftShoulder].screenPos)) {
                                curPt = &p->bones[FFBoneLeftShoulder];
                            } else if (slotIdx == FFBoneRightUpperArm && p->bones[FFBoneRightShoulder].valid &&
                                       HUDIsPointPlausible(p->bones[FFBoneRightShoulder].screenPos) &&
                                       HUDRectContainsPoint(skelFence, p->bones[FFBoneRightShoulder].screenPos)) {
                                curPt = &p->bones[FFBoneRightShoulder];
                            } else {
                                prevPt = NULL;
                                continue;
                            }
                        }
                        if (prevPt) {
                            double dx = curPt->screenPos.x - prevPt->screenPos.x;
                            double dy = curPt->screenPos.y - prevPt->screenPos.y;
                            double len = hypot(dx, dy);
                            if (len >= 1.5 && len <= maxSegLen) {
                                HUDVectorSkelSeg *seg = &outFrame->skelSegs[outFrame->skelSegCount++];
                                seg->len = len;
                                seg->cosA = dx / len;
                                seg->sinA = dy / len;
                                seg->mid = CGPointMake((prevPt->screenPos.x + curPt->screenPos.x) * 0.5,
                                                       (prevPt->screenPos.y + curPt->screenPos.y) * 0.5);
                                seg->occluded = NO;
                            }
                        }
                        prevPt = curPt;
                    }
                }
            }
        }

        if (c->hasTracer) {
            double dx = c->tracerP1.x - c->tracerP0.x;
            double dy = c->tracerP1.y - c->tracerP0.y;
            double len = hypot(dx, dy);
            if (len >= 2.0 && len < 3500.0) {
                dst->showTracer = YES;
                dst->tracerLen = len;
                dst->tracerCos = dx / len;
                dst->tracerSin = dy / len;
                dst->tracerMid = CGPointMake((c->tracerP0.x + c->tracerP1.x) * 0.5,
                                             (c->tracerP0.y + c->tracerP1.y) * 0.5);
            }
        }

        outIdx++;
    }
    outFrame->enemyCount = outIdx;
}
