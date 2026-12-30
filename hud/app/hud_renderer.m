#import "hud_renderer.h"
#import <CoreText/CoreText.h>
#import <zlib.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

static BOOL HUDIsPointPlausible(CGPoint pt) {
    return isfinite(pt.x) && isfinite(pt.y) && fabs(pt.x) < 6000.0 && fabs(pt.y) < 6000.0;
}

static void HUDSetRGBAStroke(CGContextRef ctx, CGFloat r, CGFloat g, CGFloat b, CGFloat a, CGFloat width) {
    CGContextSetRGBStrokeColor(ctx, r, g, b, a);
    CGContextSetLineWidth(ctx, width);
}

static void HUDDrawContrastedLine(CGContextRef ctx,
                                  CGPoint a,
                                  CGPoint b,
                                  CGFloat r,
                                  CGFloat g,
                                  CGFloat bcol,
                                  CGFloat alpha,
                                  CGFloat coreWidth,
                                  CGFloat outlineExtra) {
    if (!HUDIsPointPlausible(a) || !HUDIsPointPlausible(b)) return;
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, a.x, a.y);
    CGContextAddLineToPoint(ctx, b.x, b.y);
    HUDSetRGBAStroke(ctx, 0.0, 0.0, 0.0, 0.42, coreWidth + outlineExtra);
    CGContextStrokePath(ctx);

    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, a.x, a.y);
    CGContextAddLineToPoint(ctx, b.x, b.y);
    HUDSetRGBAStroke(ctx, r, g, bcol, alpha, coreWidth);
    CGContextStrokePath(ctx);
}

static void HUDDrawOutlinedText(CGContextRef ctx,
                                 NSString *text,
                                 CGPoint centerPos,
                                 CGFloat fontSize,
                                 CGFloat textR,
                                 CGFloat textG,
                                 CGFloat textB) {
    if (text.length == 0 || !HUDIsPointPlausible(centerPos)) return;

    CTFontRef font = CTFontCreateWithName(CFSTR(".SFUI-Bold"), fontSize, NULL);
    if (!font) {
        font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, fontSize, NULL);
    }
    if (!font) return;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat fgComps[4] = {textR, textG, textB, 1.0};
    CGFloat shComps[4] = {0.0, 0.0, 0.0, 0.88};
    CGColorRef fgColor = CGColorCreate(cs, fgComps);
    CGColorRef shColor = CGColorCreate(cs, shComps);

    NSDictionary *fgAttrs = @{
        (__bridge NSString *)kCTFontAttributeName: (__bridge id)font,
        (__bridge NSString *)kCTForegroundColorAttributeName: (__bridge id)fgColor,
    };

    CFAttributedStringRef fgAttrStr = CFAttributedStringCreate(
        kCFAllocatorDefault, (__bridge CFStringRef)text, (__bridge CFDictionaryRef)fgAttrs);
    if (!fgAttrStr) {
        CGColorRelease(fgColor);
        CGColorRelease(shColor);
        CGColorSpaceRelease(cs);
        CFRelease(font);
        return;
    }

    CTLineRef fgLine = CTLineCreateWithAttributedString(fgAttrStr);
    CFRelease(fgAttrStr);
    if (fgLine) {
        CGFloat ascent = 0.0, descent = 0.0, leading = 0.0;
        double lineWidth = CTLineGetTypographicBounds(fgLine, &ascent, &descent, &leading);
        CGFloat textX = centerPos.x - (CGFloat)lineWidth * 0.5;
        CGFloat baselineY = centerPos.y + (ascent - descent) * 0.5;

        CGContextSaveGState(ctx);
        CGContextSetTextMatrix(ctx, CGAffineTransformMakeScale(1.0, -1.0));
        // Clean Retina drop shadow + crisp subtle edge (no blocky pixel halo)
        CGContextSetShadowWithColor(ctx, CGSizeMake(0.0, 1.0), 2.5, shColor);
        CGContextSetTextPosition(ctx, textX, baselineY);
        CTLineDraw(fgLine, ctx);
        CGContextRestoreGState(ctx);
        CFRelease(fgLine);
    }
    CGColorRelease(fgColor);
    CGColorRelease(shColor);
    CGColorSpaceRelease(cs);
    CFRelease(font);
}

static void HUDDrawRoundedPillText(CGContextRef ctx,
                                   NSString *text,
                                   CGPoint centerPos,
                                   CGFloat fontSize,
                                   CGFloat textR,
                                   CGFloat textG,
                                   CGFloat textB) {
    if (text.length == 0 || !HUDIsPointPlausible(centerPos)) return;

    CTFontRef font = CTFontCreateWithName(CFSTR(".SFUI-Semibold"), fontSize, NULL);
    if (!font) {
        font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, fontSize, NULL);
    }
    if (!font) return;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat fgComps[4] = {textR, textG, textB, 0.98};
    CGColorRef fgColor = CGColorCreate(cs, fgComps);

    NSDictionary *attrs = @{
        (__bridge NSString *)kCTFontAttributeName: (__bridge id)font,
        (__bridge NSString *)kCTForegroundColorAttributeName: (__bridge id)fgColor,
    };
    CFAttributedStringRef attrStr = CFAttributedStringCreate(
        kCFAllocatorDefault,
        (__bridge CFStringRef)text,
        (__bridge CFDictionaryRef)attrs);
    if (!attrStr) {
        CGColorRelease(fgColor);
        CGColorSpaceRelease(cs);
        CFRelease(font);
        return;
    }

    CTLineRef line = CTLineCreateWithAttributedString(attrStr);
    CFRelease(attrStr);
    if (!line) {
        CGColorRelease(fgColor);
        CGColorSpaceRelease(cs);
        CFRelease(font);
        return;
    }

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

    // Subtle frosted dark pill behind label for legibility against bright terrain
    CGFloat radius = pillH * 0.42;
    CGPathRef pillPath = CGPathCreateWithRoundedRect(pillRect, radius, radius, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, pillPath);
    CGContextSetRGBFillColor(ctx, 0.04, 0.06, 0.10, 0.62);
    CGContextFillPath(ctx);

    CGContextAddPath(ctx, pillPath);
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.18);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextStrokePath(ctx);
    CGPathRelease(pillPath);

    // CoreText expects Y-up text matrix even inside a flipped CoreGraphics context.
    CGContextSetTextMatrix(ctx, CGAffineTransformMakeScale(1.0, -1.0));
    CGFloat textX = pillRect.origin.x + padX;
    CGFloat baselineY = pillRect.origin.y + padY + ascent;
    CGContextSetTextPosition(ctx, textX, baselineY);
    CTLineDraw(line, ctx);
    CGContextRestoreGState(ctx);

    CFRelease(line);
    CGColorRelease(fgColor);
    CGColorSpaceRelease(cs);
    CFRelease(font);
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

    memset(buf->pixels, 0, buf->byteCount);

    if (!settings || (!settings->espEnabled && !settings->showAimFov) || !scene || !scene->inMatch) {
        return;
    }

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
        CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.35);
        CGContextSetLineWidth(ctx, 2.0);
        CGContextStrokeEllipseInRect(ctx, fovRect);

        if (scene->aimLocked) {
            CGContextSetRGBStrokeColor(ctx, 1.0, 0.24, 0.30, 0.92);
        } else {
            CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.78);
        }
        CGContextSetLineWidth(ctx, 1.1);
        CGContextStrokeEllipseInRect(ctx, fovRect);
        drewAny = YES;
    }

    if (!settings->espEnabled) {
        CGContextRestoreGState(ctx);
        if (outHasDrawableContent) *outHasDrawableContent = drewAny;
        return;
    }

    // Top-center Enemy counter ("Enemies: N") — counts ALL alive enemies (including behind camera)
    int32_t displayTotal = scene->totalEnemyCount > 0 ? scene->totalEnemyCount : scene->playerCount;
    NSString *enemyHeader = [NSString stringWithFormat:@"Enemies: %d", (int)displayTotal];
    HUDDrawOutlinedText(ctx,
                        enemyHeader,
                        CGPointMake(logicalW * 0.5, 44.0),
                        21.0,
                        1.0, 0.16, 0.22);
    drewAny = YES;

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

        // 1. Top-Center crisp white tracer line
        if (settings->showLine) {
            CGPoint targetTop = CGPointMake(CGRectGetMidX(box), CGRectGetMinY(box));
            HUDDrawContrastedLine(ctx, topCenter, targetTop, 1.0, 1.0, 1.0, 0.92, 0.95, 0.7);
        }

        // 2. Crisp white 2D Bounding Box
        if (settings->showBox) {
            CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.45);
            CGContextSetLineWidth(ctx, 1.8);
            CGContextStrokeRect(ctx, box);

            CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.96);
            CGContextSetLineWidth(ctx, 1.0);
            CGContextStrokeRect(ctx, box);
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

            CGContextSetRGBFillColor(ctx, 0.04, 0.05, 0.08, 0.78);
            CGContextFillRect(ctx, trackRect);
            CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.92);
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
                CGContextSetRGBFillColor(ctx, hr, hg, hb, 0.98);
                CGContextFillRect(ctx, fillRect);
            }
        }

        // 4. Skeleton (White when visible, Red on any occluded bone segment)
        if (settings->showSkeleton) {
            for (size_t s = 0; s < kBoneSegmentCount; ++s) {
                FFBoneSlot aIdx = kBoneSegments[s].a;
                FFBoneSlot bIdx = kBoneSegments[s].b;
                const FFBonePoint *ba = &p->bones[aIdx];
                const FFBonePoint *bb = &p->bones[bIdx];

                // Fallback direct Neck -> UpperArm if Shoulder node isn't valid
                if ((aIdx == FFBoneLeftShoulder || aIdx == FFBoneRightShoulder) && !ba->valid) {
                    continue;
                }
                if ((bIdx == FFBoneLeftShoulder || bIdx == FFBoneRightShoulder) && !bb->valid) {
                    FFBoneSlot armIdx = (bIdx == FFBoneLeftShoulder) ? FFBoneLeftUpperArm : FFBoneRightUpperArm;
                    bb = &p->bones[armIdx];
                }
                if (!ba->valid || !bb->valid) continue;

                BOOL segOccluded = (ba->occluded || bb->occluded);
                if (segOccluded) {
                    HUDDrawContrastedLine(ctx, ba->screenPos, bb->screenPos,
                                          1.0, 0.16, 0.24, 0.98, 1.5, 1.2);
                } else {
                    HUDDrawContrastedLine(ctx, ba->screenPos, bb->screenPos,
                                          1.0, 1.0, 1.0, 0.95, 1.4, 1.1);
                }
            }

            if (p->bones[FFBoneHead].valid && HUDIsPointPlausible(p->bones[FFBoneHead].screenPos)) {
                CGFloat headR = fmax(2.6, fmin(9.5, CGRectGetHeight(box) * 0.085));
                CGPoint hp = p->bones[FFBoneHead].screenPos;
                CGRect hr = CGRectMake(hp.x - headR, hp.y - headR, headR * 2.0, headR * 2.0);
                CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.55);
                CGContextSetLineWidth(ctx, 2.4);
                CGContextStrokeEllipseInRect(ctx, hr);

                if (p->bones[FFBoneHead].occluded) {
                    CGContextSetRGBStrokeColor(ctx, 1.0, 0.16, 0.24, 0.98);
                } else {
                    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.96);
                }
                CGContextSetLineWidth(ctx, 1.3);
                CGContextStrokeEllipseInRect(ctx, hr);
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
                                   1.0, 1.0, 1.0);
        }

        if (settings->showDistance) {
            NSString *distStr = [NSString stringWithFormat:@"%.0fm", p->distanceMeters];
            HUDDrawRoundedPillText(ctx,
                                   distStr,
                                   CGPointMake(CGRectGetMidX(box), CGRectGetMaxY(box) + 10.0),
                                   10.0,
                                   0.85, 0.95, 1.0);
        }
    }

    CGContextRestoreGState(ctx);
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

static NSData *HUDEncodeRGBAPixelsFast(const uint8_t *rgbaPixels,
                                       uint32_t widthPx,
                                       uint32_t heightPx,
                                       size_t bytesPerRow,
                                       uint8_t **ioRawBuf,
                                       size_t *ioRawCap,
                                       uint8_t **ioZBuf,
                                       size_t *ioZCap) {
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

    // Fast scanline assembly: skip runs of transparent 0x00000000 pixels 64 bits at a time!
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
            if (v64 == 0) continue; // Fast-path skip 2 transparent pixels at once
            for (size_t k = 0; k < 8; k += 4) {
                uint8_t a = pxOut[x + k + 3];
                if (a > 0 && a < 255) {
                    uint32_t invA = (255U * 256U) / a;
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
                uint32_t r = ((uint32_t)pxOut[x]     * 255U) / a;
                uint32_t g = ((uint32_t)pxOut[x + 1] * 255U) / a;
                uint32_t b = ((uint32_t)pxOut[x + 2] * 255U) / a;
                pxOut[x]     = r > 255 ? 255 : (uint8_t)r;
                pxOut[x + 1] = g > 255 ? 255 : (uint8_t)g;
                pxOut[x + 2] = b > 255 ? 255 : (uint8_t)b;
            }
        }
    }

    // Z_RLE deflate: 3x-4x faster than standard compress2 on sparse transparent HUD overlays!
    z_stream zs;
    memset(&zs, 0, sizeof(zs));
    if (deflateInit2(&zs, Z_BEST_SPEED, Z_DEFLATED, 15, 8, Z_RLE) != Z_OK) {
        if (ownRaw) free(rawStream);
        return nil;
    }

    uLong bound = deflateBound(&zs, (uLong)rawLen);
    uint8_t *zbuf = NULL;
    BOOL ownZ = NO;
    if (ioZBuf && ioZCap) {
        if (*ioZCap < (size_t)bound) {
            uint8_t *nb = realloc(*ioZBuf, (size_t)bound);
            if (!nb) {
                deflateEnd(&zs);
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
            deflateEnd(&zs);
            if (ownRaw) free(rawStream);
            return nil;
        }
        ownZ = YES;
    }

    zs.next_in = (Bytef *)rawStream;
    zs.avail_in = (uInt)rawLen;
    zs.next_out = (Bytef *)zbuf;
    zs.avail_out = (uInt)bound;
    int zrc = deflate(&zs, Z_FINISH);
    uLong zLen = zs.total_out;
    deflateEnd(&zs);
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
    return HUDEncodeRGBAPixelsFast(rgbaPixels, widthPx, heightPx, bytesPerRow, NULL, NULL, NULL, NULL);
}

NSData *HUDRendererEncodePNG(HUDRenderTargetBuffer *buf) {
    if (!buf || !buf->pixels) return nil;
    return HUDEncodeRGBAPixelsFast((const uint8_t *)buf->pixels,
                                   buf->widthPx,
                                   buf->heightPx,
                                   buf->bytesPerRow,
                                   &buf->pngRawBuf,
                                   &buf->pngRawCap,
                                   &buf->pngZBuf,
                                   &buf->pngZCap);
}

NSData *HUDRendererBuildDiagnosticTestPNG(HUDRenderTargetBuffer *buf,
                                          CGSize portraitPts,
                                          CGFloat scale,
                                          NSInteger uiOrientation,
                                          NSString *extraLabel) {
    if (!HUDRendererPrepareBuffer(buf, portraitPts, scale)) return nil;
    memset(buf->pixels, 0, buf->byteCount);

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
    CGContextSetRGBStrokeColor(ctx, 0.18, 0.90, 1.00, 0.55);
    CGContextSetLineWidth(ctx, 1.5);
    CGContextStrokeRect(ctx, edgeBox);

    NSString *banner = extraLabel.length > 0
        ? [NSString stringWithFormat:@"PNG OVERLAY OK • %@", extraLabel]
        : @"PNG OVERLAY OK";
    HUDDrawRoundedPillText(ctx,
                           banner,
                           CGPointMake(logicalW * 0.5, 62.0),
                           12.5,
                           0.25, 0.95, 1.0);

    CGContextRestoreGState(ctx);
    return HUDRendererEncodePNG(buf);
}
