#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "ff_scene_reader.h"

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    uint32_t widthPx;
    uint32_t heightPx;
    CGFloat scale;
    CGFloat widthPt;
    CGFloat heightPt;
    NSInteger uiOrientation; // 1 = Portrait, 3 = LandscapeLeft, 4 = LandscapeRight
    size_t bytesPerRow;
    size_t byteCount;
    void * _Nullable pixels;
    uint8_t * _Nullable pngRawBuf;
    size_t pngRawCap;
    uint8_t * _Nullable pngZBuf;
    size_t pngZCap;
    CGContextRef _Nullable cgContext;
    CGColorSpaceRef _Nullable colorSpace;
    CGRect dirtyRectPt;
    CGRect prevDirtyRectPt;
    void * _Nullable zStreamPtr;
    BOOL zStreamReady;
} HUDRenderTargetBuffer;

/// Allocates or resizes a reusable RGBA CoreGraphics backing buffer matching Portrait `portraitPts` * `scale`.
BOOL HUDRendererPrepareBuffer(HUDRenderTargetBuffer *buf,
                              CGSize portraitPts,
                              CGFloat scale);

/// Releases backing memory and CoreGraphics objects inside `buf`.
void HUDRendererDestroyBuffer(HUDRenderTargetBuffer *buf);

/// Renders `scene` into Portrait `buf->pixels`, rotating the scene CTM automatically for `uiOrientation`.
void HUDRendererRenderScene(HUDRenderTargetBuffer *buf,
                            const FFSceneSnapshot * _Nullable scene,
                            const FFHUDSettings * _Nullable settings,
                            NSInteger uiOrientation,
                            BOOL * _Nullable outHasDrawableContent);

/// Produces an immutable CGImage snapshot from the rendered RGBA backing buffer.
/// Caller owns the returned CGImageRef and must release it with CGImageRelease.
CGImageRef _Nullable HUDRendererCreateCGImage(HUDRenderTargetBuffer *buf);

/// Encodes an RGBA8888 (byte-order RGBA) buffer into a compact PNG NSData.
NSData * _Nullable HUDEncodeRGBAPixelsToPNG(const uint8_t *rgbaPixels,
                                            uint32_t widthPx,
                                            uint32_t heightPx,
                                            size_t bytesPerRow);

/// Encodes `buf`'s current frame (cropped to `buf->dirtyRectPt` when valid) into a compact PNG NSData.
NSData * _Nullable HUDRendererEncodePNG(HUDRenderTargetBuffer *buf,
                                        CGRect * _Nullable outDirtyRectPt);

/// Renders a fixed diagnostic test banner + frame border PNG for verifying overlay display.
NSData * _Nullable HUDRendererBuildDiagnosticTestPNG(HUDRenderTargetBuffer *buf,
                                                     CGSize portraitPts,
                                                     CGFloat scale,
                                                     NSInteger uiOrientation,
                                                     NSString * _Nullable extraLabel);

NS_ASSUME_NONNULL_END
