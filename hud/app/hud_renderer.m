#import "hud_renderer.h"
#import <CoreText/CoreText.h>
#import <zlib.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

typedef struct {
    CGColorSpaceRef rgbSpace;
    CTFontRef fontBold21;
    CTFontRef fontBold10_5;
    CTFontRef fontSemi10;
    CTFontRef fontSemi12_5;
    CGColorRef colShadow;
    CGColorRef colWhite;
    CGColorRef colCrimson;
    CGColorRef colIceDist;
    CGColorRef colCyan;
} HUDDrawCache;

static const HUDDrawCache *HUDSharedDrawCache(void) {
    static HUDDrawCache cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache.rgbSpace = CGColorSpaceCreateDeviceRGB();
        cache.fontBold21 = CTFontCreateWithName(CFSTR(".SFUI-Bold"), 21.0, NULL);
        if (!cache.fontBold21) cache.fontBold21 = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 21.0, NULL);
        cache.fontBold10_5 = CTFontCreateWithName(CFSTR(".SFUI-Semibold"), 10.5, NULL);
        if (!cache.fontBold10_5) cache.fontBold10_5 = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 10.5, NULL);
        cache.fontSemi10 = CTFontCreateWithName(CFSTR(".SFUI-Semibold"), 10.0, NULL);
        if (!cache.fontSemi10) cache.fontSemi10 = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 10.0, NULL);
        cache.fontSemi12_5 = CTFontCreateWithName(CFSTR(".SFUI-Semibold"), 12.5, NULL);
        if (!cache.fontSemi12_5) cache.fontSemi12_5 = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12.5, NULL);

        CGFloat cSh[4] = {0.0, 0.0, 0.0, 1.0};
        CGFloat cWh[4] = {1.0, 1.0, 1.0, 1.0};
        CGFloat cCr[4] = {1.0, 0.16, 0.22, 1.0};
        CGFloat cIc[4] = {0.85, 0.95, 1.0, 1.0};
        CGFloat cCy[4] = {0.25, 0.95, 1.0, 1.0};
        cache.colShadow  = CGColorCreate(cache.rgbSpace, cSh);
        cache.colWhite   = CGColorCreate(cache.rgbSpace, cWh);
        cache.colCrimson = CGColorCreate(cache.rgbSpace, cCr);
        cache.colIceDist = CGColorCreate(cache.rgbSpace, cIc);
        cache.colCyan    = CGColorCreate(cache.rgbSpace, cCy);
    });
    return &cache;
}

static CTFontRef HUDCachedFontForSize(CGFloat fontSize) {
    const HUDDrawCache *c = HUDSharedDrawCache();
    if (fontSize >= 18.0) return c->fontBold21;
    if (fontSize >= 12.0) return c->fontSemi12_5;
    if (fontSize >= 10.3) return c->fontBold10_5;
    return c->fontSemi10;
}

static BOOL HUDIsPointPlausible(CGPoint pt) {
    return isfinite(pt.x) && isfinite(pt.y) && fabs(pt.x) < 6000.0 && fabs(pt.y) < 6000.0;
}

static CGRect HUDTransformLogicalRectToPortrait(const HUDRenderTargetBuffer *buf,
                                                NSInteger uiOrientation,
                                                CGRect r) {
    CGFloat minX = CGRectGetMinX(r), maxX = CGRectGetMaxX(r);
    CGFloat minY = CGRectGetMinY(r), maxY = CGRectGetMaxY(r);
    CGRect p = r;
    if (uiOrientation == 3) {
        p = CGRectMake(buf->widthPt - maxY, minX, maxY - minY, maxX - minX);
    } else if (uiOrientation == 4) {
        p = CGRectMake(minY, buf->heightPt - maxX, maxY - minY, maxX - minX);
    }
    CGRect bounds = CGRectMake(0.0, 0.0, buf->widthPt, buf->heightPt);
    return CGRectIntersection(p, bounds);
}

static void HUDExpandDirtyPortraitRect(HUDRenderTargetBuffer *buf,
                                       NSInteger uiOrientation,
                                       CGRect logicalRect,
                                       CGFloat marginPt) {
    CGRect padded = CGRectInset(logicalRect, -marginPt, -marginPt);
    CGRect pr = HUDTransformLogicalRectToPortrait(buf, uiOrientation, padded);
    if (CGRectIsNull(pr) || CGRectIsEmpty(pr)) return;
    if (CGRectIsEmpty(buf->dirtyRectPt)) {
        buf->dirtyRectPt = pr;
    } else {
        buf->dirtyRectPt = CGRectUnion(buf->dirtyRectPt, pr);
    }
}

static void HUDDrawOutlinedText(CGContextRef ctx,
                                NSString *text,
                                CGPoint centerPos,
                                CGFloat fontSize,
                                CGColorRef fgColor,
                                HUDRenderTargetBuffer *buf,
                                NSInteger uiOrientation) {
    if (text.length == 0 || !HUDIsPointPlausible(centerPos)) return;
    const HUDDrawCache *cache = HUDSharedDrawCache();
    CTFontRef font = HUDCachedFontForSize(fontSize);
    if (!font || !fgColor || !cache->colShadow) return;

    NSDictionary *fgAttrs = @{
        (__bridge NSString *)kCTFontAttributeName: (__bridge id)font,
        (__bridge NSString *)kCTForegroundColorAttributeName: (__bridge id)fgColor,
    };
    NSDictionary *shAttrs = @{
        (__bridge NSString *)kCTFontAttributeName: (__bridge id)font,
        (__bridge NSString *)kCTForegroundColorAttributeName: (__bridge id)cache->colShadow,
    };
    CFAttributedStringRef fgAttrStr = CFAttributedStringCreate(
        kCFAllocatorDefault, (__bridge CFStringRef)text, (__bridge CFDictionaryRef)fgAttrs);
    CFAttributedStringRef shAttrStr = CFAttributedStringCreate(
        kCFAllocatorDefault, (__bridge CFStringRef)text, (__bridge CFDictionaryRef)shAttrs);
    if (!fgAttrStr || !shAttrStr) {
        if (fgAttrStr) CFRelease(fgAttrStr);
        if (shAttrStr) CFRelease(shAttrStr);
        return;
    }

    CTLineRef fgLine = CTLineCreateWithAttributedString(fgAttrStr);
    CTLineRef shLine = CTLineCreateWithAttributedString(shAttrStr);
    CFRelease(fgAttrStr);
    CFRelease(shAttrStr);
    if (fgLine && shLine) {
        CGFloat ascent = 0.0, descent = 0.0, leading = 0.0;
        double lineWidth = CTLineGetTypographicBounds(fgLine, &ascent, &descent, &leading);
        CGFloat textX = centerPos.x - (CGFloat)lineWidth * 0.5;
        CGFloat baselineY = centerPos.y + (ascent - descent) * 0.5;

        CGContextSaveGState(ctx);
        CGContextSetTextMatrix(ctx, CGAffineTransformMakeScale(1.0, -1.0));
        CGContextSetTextPosition(ctx, textX + 0.9, baselineY + 0.9);
        CTLineDraw(shLine, ctx);
        CGContextSetTextPosition(ctx, textX, baselineY);
        CTLineDraw(fgLine, ctx);
        CGContextRestoreGState(ctx);

        if (buf) {
            CGRect r = CGRectMake(textX - 2.0, centerPos.y - (ascent + descent) * 0.6 - 2.0,
                                  (CGFloat)lineWidth + 6.0, ascent + descent + 6.0);
            HUDExpandDirtyPortraitRect(buf, uiOrientation, r, 2.0);
        }
    }
    if (fgLine) CFRelease(fgLine);
    if (shLine) CFRelease(shLine);
}

static void HUDDrawRoundedPillText(CGContextRef ctx,
                                   NSString *text,
                                   CGPoint centerPos,
                                   CGFloat fontSize,
                                   CGColorRef fgColor,
                                   HUDRenderTargetBuffer *buf,
                                   NSInteger uiOrientation) {
    if (text.length == 0 || !HUDIsPointPlausible(centerPos)) return;
    CTFontRef font = HUDCachedFontForSize(fontSize);
    if (!font || !fgColor) return;

    NSDictionary *attrs = @{
        (__bridge NSString *)kCTFontAttributeName: (__bridge id)font,
        (__bridge NSString *)kCTForegroundColorAttributeName: (__bridge id)fgColor,
    };
    CFAttributedStringRef attrStr = CFAttributedStringCreate(
        kCFAllocatorDefault,
        (__bridge CFStringRef)text,
        (__bridge CFDictionaryRef)attrs);
    if (!attrStr) return;

    CTLineRef line = CTLineCreateWithAttributedString(attrStr);
    CFRelease(attrStr);
    if (!line) return;

    CGFloat ascent = 0.0, descent = 0.0, leading = 0.0;
    double lineWidth = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
    CGFloat padX = 5.0;
    CGFloat padY = 2.0;
    CGFloat pillW = (CGFloat)lineWidth + padX * 2.0;
    CGFloat pillH = ascent + descent + padY * 2.0;
    CGRect pillRect = CGRectMake(centerPos.x - pillW * 0.5,
                                 centerPos.y - pillH * 0.5,
                                 pillW,
                                 pillH);

    // Opaque high-contrast pill backing avoids per-pixel alpha unpremultiplication division and shrinks PNG size
    CGFloat radius = pillH * 0.42;
    CGPathRef pillPath = CGPathCreateWithRoundedRect(pillRect, radius, radius, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, pillPath);
    CGContextSetRGBFillColor(ctx, 0.04, 0.06, 0.10, 1.0);
    CGContextFillPath(ctx);

    CGContextAddPath(ctx, pillPath);
    CGContextSetRGBStrokeColor(ctx, 0.25, 0.29, 0.36, 1.0);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextStrokePath(ctx);
    CGPathRelease(pillPath);

    CGContextSetTextMatrix(ctx, CGAffineTransformMakeScale(1.0, -1.0));
    CGFloat textX = pillRect.origin.x + padX;
    CGFloat baselineY = pillRect.origin.y + padY + ascent;
    CGContextSetTextPosition(ctx, textX, baselineY);
    CTLineDraw(line, ctx);
    CGContextRestoreGState(ctx);

    if (buf) {
        HUDExpandDirtyPortraitRect(buf, uiOrientation, pillRect, 2.0);
    }

    CFRelease(line);
}

BOOL HUDRendererPrepareBuffer(HUDRenderTargetBuffer *buf,
                              CGSize screenPts,
                              CGFloat scale) {
    if (!buf || screenPts.width <= 1.0 || screenPts.height <= 1.0) return NO;
    if (scale < 1.0) scale = 1.0;
    if (scale > 2.0) scale = 2.0; // Cap at 2x so 60Hz BGRA buffer stays compact and fast

    uint32_t wPx = (uint32_t)llround(screenPts.width * scale);
    uint32_t hPx = (uint32_t)llround(screenPts.height * scale);
    if (wPx == 0 || hPx == 0) return NO;

    if (buf->pixels &&
        buf->widthPx == wPx &&
        buf->heightPx == hPx &&
        fabs(buf->scale - scale) < 0.01 &&
        buf->cgContext) {
        return YES;
    }

    HUDRendererDestroyBuffer(buf);

    size_t bpr = ((size_t)wPx * 4 + 63) & ~((size_t)63);
    size_t bytes = bpr * (size_t)hPx;
    void *mem = calloc(1, bytes);
    if (!mem) return NO;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    if (!cs) {
        free(mem);
        return NO;
    }

    CGBitmapInfo info = (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big;
    CGContextRef ctx = CGBitmapContextCreate(mem, wPx, hPx, 8, bpr, cs, info);
    if (!ctx) {
        CGColorSpaceRelease(cs);
        free(mem);
        return NO;
    }

    // Flip CTM so (0, 0) is top-left in UIKit points, matching row 0 of CGImage output.
    CGContextTranslateCTM(ctx, 0.0, (CGFloat)hPx);
    CGContextScaleCTM(ctx, scale, -scale);
    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetAllowsFontSmoothing(ctx, true);
    CGContextSetShouldSmoothFonts(ctx, false);
    CGContextSetAllowsFontSubpixelPositioning(ctx, true);
    CGContextSetShouldSubpixelPositionFonts(ctx, true);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);

    buf->widthPx = wPx;
    buf->heightPx = hPx;
    buf->scale = scale;
    buf->widthPt = (CGFloat)wPx / scale;
    buf->heightPt = (CGFloat)hPx / scale;
    buf->bytesPerRow = bpr;
    buf->byteCount = bytes;
    buf->pixels = mem;
    buf->cgContext = ctx;
    buf->colorSpace = cs;
    return YES;
}

void HUDRendererDestroyBuffer(HUDRenderTargetBuffer *buf) {
    if (!buf) return;
    if (buf->cgContext) {
        CGContextRelease(buf->cgContext);
        buf->cgContext = NULL;
    }
    if (buf->colorSpace) {
        CGColorSpaceRelease(buf->colorSpace);
        buf->colorSpace = NULL;
    }
    if (buf->pixels) {
        free(buf->pixels);
        buf->pixels = NULL;
    }
    if (buf->pngRawBuf) {
        free(buf->pngRawBuf);
        buf->pngRawBuf = NULL;
    }
    if (buf->pngZBuf) {
        free(buf->pngZBuf);
        buf->pngZBuf = NULL;
    }
    buf->pngRawCap = 0;
    buf->pngZCap = 0;
    buf->widthPx = 0;
    buf->heightPx = 0;
    buf->byteCount = 0;
    buf->dirtyRectPt = CGRectZero;
    buf->prevDirtyRectPt = CGRectZero;
    if (buf->zStreamPtr) {
        if (buf->zStreamReady) {
            deflateEnd((z_stream *)buf->zStreamPtr);
            buf->zStreamReady = NO;
        }
        free(buf->zStreamPtr);
        buf->zStreamPtr = NULL;
    }
}

static void HUDSelectHealthColor(float pct,
                                 CGFloat *outR,
                                 CGFloat *outG,
                                 CGFloat *outB) {
    if (pct > 0.75f) {
        // > 75%: Vivid Green
        *outR = 0.13; *outG = 0.90; *outB = 0.41;
    } else if (pct >= 0.50f) {
        // 50% .. 75%: Orange
        *outR = 1.00; *outG = 0.55; *outB = 0.10;
    } else if (pct >= 0.25f) {
        // 25% .. 50%: Yellow
        *outR = 1.00; *outG = 0.88; *outB = 0.20;
    } else {
        // < 25%: Red
        *outR = 1.00; *outG = 0.18; *outB = 0.26;
    }
}

void HUDRendererRenderScene(HUDRenderTargetBuffer *buf,
                            const FFSceneSnapshot *scene,
                            const FFHUDSettings *settings,
                            NSInteger uiOrientation,
                            BOOL *outHasDrawableContent) {
    if (outHasDrawableContent) *outHasDrawableContent = NO;
    if (!buf || !buf->pixels || !buf->cgContext) return;

    // Clear only previous dirty row band when localized (avoids clearing 1.5-3.3 MB when idle/sparse)
    if (!CGRectIsEmpty(buf->prevDirtyRectPt) && buf->heightPt > 1.0 && buf->bytesPerRow > 0) {
        CGFloat minYPx = floor(CGRectGetMinY(buf->prevDirtyRectPt) * buf->scale) - 2.0;
        CGFloat maxYPx = ceil(CGRectGetMaxY(buf->prevDirtyRectPt) * buf->scale) + 2.0;
        int32_t y0 = (int32_t)fmax(0.0, minYPx);
        int32_t y1 = (int32_t)fmin((double)buf->heightPx, maxYPx);
        if (y1 > y0 && (uint32_t)(y1 - y0) * 4 < buf->heightPx * 3) {
            memset((uint8_t *)buf->pixels + (size_t)y0 * buf->bytesPerRow,
                   0,
                   (size_t)(y1 - y0) * buf->bytesPerRow);
        } else {
            memset(buf->pixels, 0, buf->byteCount);
        }
    } else {
        memset(buf->pixels, 0, buf->byteCount);
    }
    buf->dirtyRectPt = CGRectZero;

    if (!settings || (!settings->espEnabled && !settings->showAimFov) || !scene || !scene->inMatch) {
        buf->prevDirtyRectPt = CGRectZero;
        return;
    }

    const HUDDrawCache *cache = HUDSharedDrawCache();
    CGContextRef ctx = buf->cgContext;
    CGContextSaveGState(ctx);
    CGFloat logicalW = buf->widthPt;
    CGFloat logicalH = buf->heightPt;
    if (uiOrientation == 3) {
        // LandscapeLeft (notch on left): +90 deg into Portrait buffer
        CGContextTranslateCTM(ctx, buf->widthPt, 0.0);
        CGContextRotateCTM(ctx, M_PI_2);
        logicalW = buf->heightPt;
        logicalH = buf->widthPt;
    } else if (uiOrientation == 4) {
        // LandscapeRight (notch on right): -90 deg into Portrait buffer
        CGContextTranslateCTM(ctx, 0.0, buf->heightPt);
        CGContextRotateCTM(ctx, -M_PI_2);
        logicalW = buf->heightPt;
        logicalH = buf->widthPt;
    }

    CGPoint topCenter = CGPointMake(logicalW * 0.5, 0.0);
    BOOL drewAny = NO;

    // Centered Aim FOV Circle (crisp Retina ring; highlights crimson-amber while locked)
    if (settings->showAimFov) {
        CGFloat radius = fmax(40.0, fmin(260.0, (CGFloat)settings->aimFovRadius));
        CGRect fovRect = CGRectMake(logicalW * 0.5 - radius, logicalH * 0.5 - radius, radius * 2.0, radius * 2.0);
        CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 1.0);
        CGContextSetLineWidth(ctx, 2.0);
        CGContextStrokeEllipseInRect(ctx, fovRect);

        if (scene->aimLocked) {
            CGContextSetRGBStrokeColor(ctx, 1.0, 0.24, 0.30, 1.0);
        } else {
            CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 1.0);
        }
        CGContextSetLineWidth(ctx, 1.1);
        CGContextStrokeEllipseInRect(ctx, fovRect);
        HUDExpandDirtyPortraitRect(buf, uiOrientation, fovRect, 3.0);
        drewAny = YES;
    }

    if (!settings->espEnabled) {
        CGContextRestoreGState(ctx);
        buf->prevDirtyRectPt = buf->dirtyRectPt;
        if (outHasDrawableContent) *outHasDrawableContent = drewAny;
        return;
    }

    // Top-center Enemy counter ("Enemies: N") — skip when 0 alive enemies so empty HUD costs 0 transport
    int32_t displayTotal = scene->totalEnemyCount > 0 ? scene->totalEnemyCount : scene->playerCount;
    if (displayTotal > 0) {
        NSString *enemyHeader = [NSString stringWithFormat:@"Enemies: %d", (int)displayTotal];
        HUDDrawOutlinedText(ctx,
                            enemyHeader,
                            CGPointMake(logicalW * 0.5, 44.0),
                            21.0,
                            cache->colCrimson,
                            buf,
                            uiOrientation);
        drewAny = YES;
    }

    typedef struct {
        FFBoneSlot a;
        FFBoneSlot b;
    } HUDBoneSegment;

    static const HUDBoneSegment kBoneSegments[] = {
        {FFBoneHead, FFBoneNeck},
        {FFBoneNeck, FFBoneSpine},
        {FFBoneSpine, FFBoneHips},
        {FFBoneNeck, FFBoneLeftShoulder},
        {FFBoneLeftShoulder, FFBoneLeftUpperArm},
        {FFBoneLeftUpperArm, FFBoneLeftForeArm},
        {FFBoneLeftForeArm, FFBoneLeftHand},
        {FFBoneNeck, FFBoneRightShoulder},
        {FFBoneRightShoulder, FFBoneRightUpperArm},
        {FFBoneRightUpperArm, FFBoneRightForeArm},
        {FFBoneRightForeArm, FFBoneRightHand},
        {FFBoneHips, FFBoneLeftThigh},
        {FFBoneLeftThigh, FFBoneLeftFoot},
        {FFBoneHips, FFBoneRightThigh},
        {FFBoneRightThigh, FFBoneRightFoot},
    };
    static const size_t kBoneSegmentCount = sizeof(kBoneSegments) / sizeof(kBoneSegments[0]);

    CGMutablePathRef tracerShadowPath = CGPathCreateMutable();
    CGMutablePathRef tracerWhitePath  = CGPathCreateMutable();
    CGMutablePathRef skelShadowPath   = CGPathCreateMutable();
    CGMutablePathRef skelWhitePath    = CGPathCreateMutable();
    CGMutablePathRef skelRedPath      = CGPathCreateMutable();
    CGRect boxRects[FF_MAX_PLAYERS];
    int boxCount = 0;

    for (int i = 0; i < scene->playerCount && i < FF_MAX_PLAYERS; ++i) {
        const FFPlayerSnapshot *p = &scene->players[i];
        if (p->isDead || p->isTeammate) continue;

        CGRect box = p->box2D;
        BOOL hasBox = p->hasBox2D &&
                      isfinite(box.origin.x) && isfinite(box.origin.y) &&
                      isfinite(box.size.width) && isfinite(box.size.height) &&
                      box.size.width >= 2.0 && box.size.height >= 4.0 &&
                      box.size.width < 3000.0 && box.size.height < 3000.0;

        if (!hasBox && (p->hasHead || p->hasRoot)) {
            CGPoint anchor = p->hasHead ? p->headScreen : p->rootScreen;
            if (!HUDIsPointPlausible(anchor)) continue;
            CGFloat estH = fmax(16.0, fmin(180.0, 260.0 / fmax(1.5, (double)p->distanceMeters)));
            CGFloat estW = estH * 0.54;
            box = CGRectMake(anchor.x - estW * 0.5,
                             p->hasHead ? anchor.y : (anchor.y - estH),
                             estW,
                             estH);
            hasBox = YES;
        }
        if (!hasBox) continue;

        drewAny = YES;
        HUDExpandDirtyPortraitRect(buf, uiOrientation, box, 4.0);

        // 1. Top-Center crisp white tracer line (batched)
        if (settings->showLine) {
            CGPoint targetTop = CGPointMake(CGRectGetMidX(box), CGRectGetMinY(box));
            if (HUDIsPointPlausible(targetTop)) {
                CGPathMoveToPoint(tracerShadowPath, NULL, topCenter.x, topCenter.y);
                CGPathAddLineToPoint(tracerShadowPath, NULL, targetTop.x, targetTop.y);
                CGPathMoveToPoint(tracerWhitePath, NULL, topCenter.x, topCenter.y);
                CGPathAddLineToPoint(tracerWhitePath, NULL, targetTop.x, targetTop.y);
                HUDExpandDirtyPortraitRect(buf, uiOrientation,
                                           CGRectMake(fmin(topCenter.x, targetTop.x),
                                                      fmin(topCenter.y, targetTop.y),
                                                      fabs(targetTop.x - topCenter.x),
                                                      fabs(targetTop.y - topCenter.y)),
                                           2.5);
            }
        }

        // 2. Collect 2D Bounding Box for batched CGContextStrokeRects
        if (settings->showBox && boxCount < FF_MAX_PLAYERS) {
            boxRects[boxCount++] = box;
        }

        // 3. Left-side vertical Health Bar (>75% Green, 50-75% Orange, 25-50% Yellow, <25% Red)
        if (settings->showHP) {
            int32_t maxHp = p->maxHp > 0 ? p->maxHp : 200;
            float pct = (float)p->hp / (float)maxHp;
            if (pct < 0.0f) pct = 0.0f;
            if (pct > 1.0f) pct = 1.0f;

            CGFloat barW = 3.6;
            CGFloat barGap = 4.5;
            CGFloat barH = fmax(10.0, CGRectGetHeight(box));
            CGFloat barX = CGRectGetMinX(box) - barGap - barW;
            CGFloat barY = CGRectGetMinY(box);
            CGRect trackRect = CGRectMake(barX, barY, barW, barH);
            HUDExpandDirtyPortraitRect(buf, uiOrientation, trackRect, 2.0);

            CGContextSetRGBFillColor(ctx, 0.04, 0.05, 0.08, 1.0);
            CGContextFillRect(ctx, trackRect);
            CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 1.0);
            CGContextSetLineWidth(ctx, 0.8);
            CGContextStrokeRect(ctx, trackRect);

            CGFloat hr = 0, hg = 1, hb = 0;
            HUDSelectHealthColor(pct, &hr, &hg, &hb);
            CGFloat fillH = (barH - 1.2) * pct;
            if (fillH > 0.5) {
                CGRect fillRect = CGRectMake(barX + 0.6,
                                             barY + barH - 0.6 - fillH,
                                             barW - 1.2,
                                             fillH);
                CGContextSetRGBFillColor(ctx, hr, hg, hb, 1.0);
                CGContextFillRect(ctx, fillRect);
            }
        }

        // 4. Skeleton segments (batched into white vs red paths)
        if (settings->showSkeleton) {
            for (size_t s = 0; s < kBoneSegmentCount; ++s) {
                FFBoneSlot aIdx = kBoneSegments[s].a;
                FFBoneSlot bIdx = kBoneSegments[s].b;
                const FFBonePoint *ba = &p->bones[aIdx];
                const FFBonePoint *bb = &p->bones[bIdx];

                if ((aIdx == FFBoneLeftShoulder || aIdx == FFBoneRightShoulder) && !ba->valid) continue;
                if ((bIdx == FFBoneLeftShoulder || bIdx == FFBoneRightShoulder) && !bb->valid) {
                    FFBoneSlot armIdx = (bIdx == FFBoneLeftShoulder) ? FFBoneLeftUpperArm : FFBoneRightUpperArm;
                    bb = &p->bones[armIdx];
                }
                if (!ba->valid || !bb->valid ||
                    !HUDIsPointPlausible(ba->screenPos) || !HUDIsPointPlausible(bb->screenPos)) continue;

                BOOL segOccluded = (ba->occluded || bb->occluded);
                CGMutablePathRef targetPath = segOccluded ? skelRedPath : skelWhitePath;
                CGPathMoveToPoint(skelShadowPath, NULL, ba->screenPos.x, ba->screenPos.y);
                CGPathAddLineToPoint(skelShadowPath, NULL, bb->screenPos.x, bb->screenPos.y);
                CGPathMoveToPoint(targetPath, NULL, ba->screenPos.x, ba->screenPos.y);
                CGPathAddLineToPoint(targetPath, NULL, bb->screenPos.x, bb->screenPos.y);
            }

            if (p->bones[FFBoneHead].valid && HUDIsPointPlausible(p->bones[FFBoneHead].screenPos)) {
                CGFloat headR = fmax(2.6, fmin(9.5, CGRectGetHeight(box) * 0.085));
                CGPoint hp = p->bones[FFBoneHead].screenPos;
                CGRect hr = CGRectMake(hp.x - headR, hp.y - headR, headR * 2.0, headR * 2.0);
                CGPathAddEllipseInRect(skelShadowPath, NULL, hr);
                CGPathAddEllipseInRect(p->bones[FFBoneHead].occluded ? skelRedPath : skelWhitePath, NULL, hr);
            }
        }

        // 5. Player Name label above box & Distance label below box
        if (settings->showName) {
            NSString *nameStr = (p->name[0] != '\0')
                ? [NSString stringWithUTF8String:p->name]
                : @"Player";
            if (!nameStr || nameStr.length == 0) nameStr = @"Player";
            HUDDrawRoundedPillText(ctx,
                                   nameStr,
                                   CGPointMake(CGRectGetMidX(box), CGRectGetMinY(box) - 10.0),
                                   10.5,
                                   cache->colWhite,
                                   buf,
                                   uiOrientation);
        }

        if (settings->showDistance) {
            NSString *distStr = [NSString stringWithFormat:@"%.0fm", p->distanceMeters];
            HUDDrawRoundedPillText(ctx,
                                   distStr,
                                   CGPointMake(CGRectGetMidX(box), CGRectGetMaxY(box) + 10.0),
                                   10.0,
                                   cache->colIceDist,
                                   buf,
                                   uiOrientation);
        }
    }

    // Flush batched tracer, box, and skeleton paths
    if (!CGPathIsEmpty(tracerShadowPath)) {
        CGContextAddPath(ctx, tracerShadowPath);
        CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.85);
        CGContextSetLineWidth(ctx, 1.65);
        CGContextStrokePath(ctx);

        CGContextAddPath(ctx, tracerWhitePath);
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 1.0);
        CGContextSetLineWidth(ctx, 0.95);
        CGContextStrokePath(ctx);
    }
    if (boxCount > 0) {
        CGContextAddRects(ctx, boxRects, (size_t)boxCount);
        CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.92);
        CGContextSetLineWidth(ctx, 1.8);
        CGContextStrokePath(ctx);

        CGContextAddRects(ctx, boxRects, (size_t)boxCount);
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 1.0);
        CGContextSetLineWidth(ctx, 1.0);
        CGContextStrokePath(ctx);
    }
    if (!CGPathIsEmpty(skelShadowPath)) {
        CGContextAddPath(ctx, skelShadowPath);
        CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.95);
        CGContextSetLineWidth(ctx, 2.5);
        CGContextStrokePath(ctx);
    }
    if (!CGPathIsEmpty(skelWhitePath)) {
        CGContextAddPath(ctx, skelWhitePath);
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 1.0);
        CGContextSetLineWidth(ctx, 1.4);
        CGContextStrokePath(ctx);
    }
    if (!CGPathIsEmpty(skelRedPath)) {
        CGContextAddPath(ctx, skelRedPath);
        CGContextSetRGBStrokeColor(ctx, 1.0, 0.16, 0.24, 1.0);
        CGContextSetLineWidth(ctx, 1.5);
        CGContextStrokePath(ctx);
    }

    CGPathRelease(tracerShadowPath);
    CGPathRelease(tracerWhitePath);
    CGPathRelease(skelShadowPath);
    CGPathRelease(skelWhitePath);
    CGPathRelease(skelRedPath);

    CGContextRestoreGState(ctx);
    buf->prevDirtyRectPt = buf->dirtyRectPt;
    if (outHasDrawableContent) {
        *outHasDrawableContent = drewAny;
    }
}

CGImageRef HUDRendererCreateCGImage(HUDRenderTargetBuffer *buf) {
    if (!buf || !buf->cgContext) return NULL;
    return CGBitmapContextCreateImage(buf->cgContext);
}

static void HUDWriteBE32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v >> 24);
    p[1] = (uint8_t)(v >> 16);
    p[2] = (uint8_t)(v >> 8);
    p[3] = (uint8_t)(v & 0xff);
}

static void HUDAppendPNGChunk(NSMutableData *out, const char type[4], const void *data, uint32_t len) {
    uint8_t hdr[8];
    HUDWriteBE32(hdr, len);
    memcpy(hdr + 4, type, 4);
    [out appendBytes:hdr length:8];
    if (len > 0 && data) {
        [out appendBytes:data length:len];
    }
    uLong crc = crc32(0L, Z_NULL, 0);
    crc = crc32(crc, (const Bytef *)type, 4);
    if (len > 0 && data) {
        crc = crc32(crc, (const Bytef *)data, (uInt)len);
    }
    uint8_t crcBE[4];
    HUDWriteBE32(crcBE, (uint32_t)crc);
    [out appendBytes:crcBE length:4];
}

static const uint16_t *HUDInvAlphaLUT(void) {
    static uint16_t lut[256];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (uint32_t a = 1; a < 255; ++a) {
            lut[a] = (uint16_t)((255U * 256U + (a >> 1)) / a);
        }
    });
    return lut;
}

static NSData *HUDEncodeRGBAPixelsFast(const uint8_t *rgbaPixels,
                                       uint32_t widthPx,
                                       uint32_t heightPx,
                                       size_t bytesPerRow,
                                       uint8_t **ioRawBuf,
                                       size_t *ioRawCap,
                                       uint8_t **ioZBuf,
                                       size_t *ioZCap,
                                       void **ioZStreamPtr,
                                       BOOL *ioZStreamReady) {
    if (!rgbaPixels || widthPx == 0 || heightPx == 0) return nil;

    size_t rowBytes = (size_t)widthPx * 4;
    if (bytesPerRow < rowBytes) return nil;
    size_t scanlineBytes = 1 + rowBytes;
    size_t rawLen = scanlineBytes * (size_t)heightPx;

    uint8_t *rawStream = NULL;
    BOOL ownRaw = NO;
    if (ioRawBuf && ioRawCap) {
        if (*ioRawCap < rawLen) {
            uint8_t *nb = realloc(*ioRawBuf, rawLen);
            if (!nb) return nil;
            *ioRawBuf = nb;
            *ioRawCap = rawLen;
        }
        rawStream = *ioRawBuf;
    } else {
        rawStream = malloc(rawLen);
        if (!rawStream) return nil;
        ownRaw = YES;
    }

    const uint16_t *invLUT = HUDInvAlphaLUT();

    // Fast scanline assembly: skip runs of transparent 0x00000000 pixels 64 bits at a time + LUT unpremul
    for (uint32_t y = 0; y < heightPx; ++y) {
        const uint8_t *src = rgbaPixels + (size_t)y * bytesPerRow;
        uint8_t *dst = rawStream + (size_t)y * scanlineBytes;
        dst[0] = 0; // Filter None
        uint8_t *pxOut = dst + 1;
        memcpy(pxOut, src, rowBytes);

        size_t x = 0;
        for (; x + 8 <= rowBytes; x += 8) {
            uint64_t v64;
            memcpy(&v64, pxOut + x, 8);
            if (v64 == 0) continue;
            for (size_t k = 0; k < 8; k += 4) {
                uint8_t a = pxOut[x + k + 3];
                if (a > 0 && a < 255) {
                    uint32_t invA = invLUT[a];
                    uint32_t r = ((uint32_t)pxOut[x + k]     * invA) >> 8;
                    uint32_t g = ((uint32_t)pxOut[x + k + 1] * invA) >> 8;
                    uint32_t b = ((uint32_t)pxOut[x + k + 2] * invA) >> 8;
                    pxOut[x + k]     = r > 255 ? 255 : (uint8_t)r;
                    pxOut[x + k + 1] = g > 255 ? 255 : (uint8_t)g;
                    pxOut[x + k + 2] = b > 255 ? 255 : (uint8_t)b;
                }
            }
        }
        for (; x < rowBytes; x += 4) {
            uint8_t a = pxOut[x + 3];
            if (a > 0 && a < 255) {
                uint32_t invA = invLUT[a];
                uint32_t r = ((uint32_t)pxOut[x]     * invA) >> 8;
                uint32_t g = ((uint32_t)pxOut[x + 1] * invA) >> 8;
                uint32_t b = ((uint32_t)pxOut[x + 2] * invA) >> 8;
                pxOut[x]     = r > 255 ? 255 : (uint8_t)r;
                pxOut[x + 1] = g > 255 ? 255 : (uint8_t)g;
                pxOut[x + 2] = b > 255 ? 255 : (uint8_t)b;
            }
        }
    }

    z_stream localZS;
    z_stream *zs = &localZS;
    BOOL ownZS = YES;
    if (ioZStreamPtr && ioZStreamReady) {
        if (!*ioZStreamPtr) {
            *ioZStreamPtr = calloc(1, sizeof(z_stream));
        }
        if (*ioZStreamPtr) {
            zs = (z_stream *)(*ioZStreamPtr);
            ownZS = NO;
            if (!*ioZStreamReady) {
                memset(zs, 0, sizeof(*zs));
                if (deflateInit2(zs, Z_BEST_SPEED, Z_DEFLATED, 15, 8, Z_RLE) != Z_OK) {
                    if (ownRaw) free(rawStream);
                    return nil;
                }
                *ioZStreamReady = YES;
            } else {
                if (deflateReset(zs) != Z_OK) {
                    deflateEnd(zs);
                    memset(zs, 0, sizeof(*zs));
                    if (deflateInit2(zs, Z_BEST_SPEED, Z_DEFLATED, 15, 8, Z_RLE) != Z_OK) {
                        *ioZStreamReady = NO;
                        if (ownRaw) free(rawStream);
                        return nil;
                    }
                }
            }
        }
    }
    if (ownZS) {
        memset(zs, 0, sizeof(*zs));
        if (deflateInit2(zs, Z_BEST_SPEED, Z_DEFLATED, 15, 8, Z_RLE) != Z_OK) {
            if (ownRaw) free(rawStream);
            return nil;
        }
    }

    uLong bound = deflateBound(zs, (uLong)rawLen);
    uint8_t *zbuf = NULL;
    BOOL ownZ = NO;
    if (ioZBuf && ioZCap) {
        if (*ioZCap < (size_t)bound) {
            uint8_t *nb = realloc(*ioZBuf, (size_t)bound);
            if (!nb) {
                if (ownZS) deflateEnd(zs);
                if (ownRaw) free(rawStream);
                return nil;
            }
            *ioZBuf = nb;
            *ioZCap = (size_t)bound;
        }
        zbuf = *ioZBuf;
    } else {
        zbuf = malloc((size_t)bound);
        if (!zbuf) {
            if (ownZS) deflateEnd(zs);
            if (ownRaw) free(rawStream);
            return nil;
        }
        ownZ = YES;
    }

    zs->next_in = (Bytef *)rawStream;
    zs->avail_in = (uInt)rawLen;
    zs->next_out = (Bytef *)zbuf;
    zs->avail_out = (uInt)bound;
    int zrc = deflate(zs, Z_FINISH);
    uLong zLen = zs->total_out;
    if (ownZS) deflateEnd(zs);
    if (ownRaw) free(rawStream);
    if (zrc != Z_STREAM_END) {
        if (ownZ) free(zbuf);
        return nil;
    }

    NSMutableData *png = [NSMutableData dataWithCapacity:(NSUInteger)zLen + 64];
    static const uint8_t kPNGSig[8] = {0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a};
    [png appendBytes:kPNGSig length:8];

    uint8_t ihdr[13] = {0};
    HUDWriteBE32(ihdr + 0, widthPx);
    HUDWriteBE32(ihdr + 4, heightPx);
    ihdr[8] = 8;  // 8-bit depth
    ihdr[9] = 6;  // RGBA
    ihdr[10] = 0; // Deflate
    ihdr[11] = 0; // Adaptive filtering
    ihdr[12] = 0; // No interlace
    HUDAppendPNGChunk(png, "IHDR", ihdr, sizeof(ihdr));
    HUDAppendPNGChunk(png, "IDAT", zbuf, (uint32_t)zLen);
    HUDAppendPNGChunk(png, "IEND", NULL, 0);

    if (ownZ) free(zbuf);
    return png;
}

NSData *HUDEncodeRGBAPixelsToPNG(const uint8_t *rgbaPixels,
                                uint32_t widthPx,
                                uint32_t heightPx,
                                size_t bytesPerRow) {
    return HUDEncodeRGBAPixelsFast(rgbaPixels, widthPx, heightPx, bytesPerRow,
                                   NULL, NULL, NULL, NULL, NULL, NULL);
}

NSData *HUDRendererEncodePNG(HUDRenderTargetBuffer *buf, CGRect *outDirtyRectPt) {
    if (!buf || !buf->pixels || buf->widthPx == 0 || buf->heightPx == 0) return nil;

    uint32_t cropX = 0, cropY = 0, cropW = buf->widthPx, cropH = buf->heightPx;
    CGRect framePt = CGRectMake(0.0, 0.0, buf->widthPt, buf->heightPt);

    if (!CGRectIsEmpty(buf->dirtyRectPt) && buf->scale > 0.0) {
        int32_t x0 = (int32_t)floor(CGRectGetMinX(buf->dirtyRectPt) * buf->scale) - 2;
        int32_t y0 = (int32_t)floor(CGRectGetMinY(buf->dirtyRectPt) * buf->scale) - 2;
        int32_t x1 = (int32_t)ceil(CGRectGetMaxX(buf->dirtyRectPt) * buf->scale) + 2;
        int32_t y1 = (int32_t)ceil(CGRectGetMaxY(buf->dirtyRectPt) * buf->scale) + 2;
        if (x0 < 0) x0 = 0;
        if (y0 < 0) y0 = 0;
        if (x1 > (int32_t)buf->widthPx) x1 = (int32_t)buf->widthPx;
        if (y1 > (int32_t)buf->heightPx) y1 = (int32_t)buf->heightPx;
        if (x1 > x0 && y1 > y0) {
            uint64_t cropArea = (uint64_t)(x1 - x0) * (uint64_t)(y1 - y0);
            uint64_t fullArea = (uint64_t)buf->widthPx * (uint64_t)buf->heightPx;
            if (cropArea * 4ULL < fullArea * 3ULL) {
                cropX = (uint32_t)x0;
                cropY = (uint32_t)y0;
                cropW = (uint32_t)(x1 - x0);
                cropH = (uint32_t)(y1 - y0);
                framePt = CGRectMake((CGFloat)cropX / buf->scale,
                                     (CGFloat)cropY / buf->scale,
                                     (CGFloat)cropW / buf->scale,
                                     (CGFloat)cropH / buf->scale);
            }
        }
    }

    if (outDirtyRectPt) *outDirtyRectPt = framePt;
    const uint8_t *startPx = (const uint8_t *)buf->pixels +
                             (size_t)cropY * buf->bytesPerRow +
                             (size_t)cropX * 4ULL;
    return HUDEncodeRGBAPixelsFast(startPx,
                                   cropW,
                                   cropH,
                                   buf->bytesPerRow,
                                   &buf->pngRawBuf,
                                   &buf->pngRawCap,
                                   &buf->pngZBuf,
                                   &buf->pngZCap,
                                   &buf->zStreamPtr,
                                   &buf->zStreamReady);
}

NSData *HUDRendererBuildDiagnosticTestPNG(HUDRenderTargetBuffer *buf,
                                          CGSize portraitPts,
                                          CGFloat scale,
                                          NSInteger uiOrientation,
                                          NSString *extraLabel) {
    if (!HUDRendererPrepareBuffer(buf, portraitPts, scale)) return nil;
    memset(buf->pixels, 0, buf->byteCount);
    buf->dirtyRectPt = CGRectZero;

    const HUDDrawCache *cache = HUDSharedDrawCache();
    CGContextRef ctx = buf->cgContext;
    CGContextSaveGState(ctx);
    CGFloat logicalW = buf->widthPt;
    CGFloat logicalH = buf->heightPt;
    if (uiOrientation == 3) {
        CGContextTranslateCTM(ctx, buf->widthPt, 0.0);
        CGContextRotateCTM(ctx, M_PI_2);
        logicalW = buf->heightPt;
        logicalH = buf->widthPt;
    } else if (uiOrientation == 4) {
        CGContextTranslateCTM(ctx, 0.0, buf->heightPt);
        CGContextRotateCTM(ctx, -M_PI_2);
        logicalW = buf->heightPt;
        logicalH = buf->widthPt;
    }

    // Crisp outer border & test pill drawn through the PNG image pipeline
    CGRect edgeBox = CGRectMake(8.0, 8.0, logicalW - 16.0, logicalH - 16.0);
    CGContextSetRGBStrokeColor(ctx, 0.18, 0.90, 1.00, 1.0);
    CGContextSetLineWidth(ctx, 1.5);
    CGContextStrokeRect(ctx, edgeBox);

    NSString *banner = extraLabel.length > 0
        ? [NSString stringWithFormat:@"PNG OVERLAY OK • %@", extraLabel]
        : @"PNG OVERLAY OK";
    HUDDrawRoundedPillText(ctx,
                           banner,
                           CGPointMake(logicalW * 0.5, 62.0),
                           12.5,
                           cache->colCyan,
                           buf,
                           uiOrientation);

    CGContextRestoreGState(ctx);
    buf->dirtyRectPt = CGRectMake(0.0, 0.0, buf->widthPt, buf->heightPt);
    buf->prevDirtyRectPt = buf->dirtyRectPt;
    return HUDRendererEncodePNG(buf, NULL);
}
