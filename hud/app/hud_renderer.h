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
    size_t bytesPerRow;
    size_t byteCount;
    void * _Nullable pixels;
    CGContextRef _Nullable cgContext;
    CGColorSpaceRef _Nullable colorSpace;
} HUDRenderTargetBuffer;

/// Allocates or resizes a reusable BGRA CoreGraphics backing buffer matching `screenPts` * `scale`.
BOOL HUDRendererPrepareBuffer(HUDRenderTargetBuffer *buf,
                              CGSize screenPts,
                              CGFloat scale);

/// Releases backing memory and CoreGraphics objects inside `buf`.
void HUDRendererDestroyBuffer(HUDRenderTargetBuffer *buf);

/// Renders the current `FFSceneSnapshot` telemetry layer into `buf->pixels`.
/// Sets `*outHasDrawableContent` to YES if at least one entity graphic was drawn.
void HUDRendererRenderScene(HUDRenderTargetBuffer *buf,
                            const FFSceneSnapshot * _Nullable scene,
                            const FFHUDSettings * _Nullable settings,
                            BOOL * _Nullable outHasDrawableContent);

/// Produces an immutable CGImage snapshot from the rendered RGBA backing buffer.
/// Caller owns the returned CGImageRef and must release it with CGImageRelease.
CGImageRef _Nullable HUDRendererCreateCGImage(HUDRenderTargetBuffer *buf);

/// Encodes an RGBA8888 (byte-order RGBA) buffer into a compact PNG NSData.
NSData * _Nullable HUDEncodeRGBAPixelsToPNG(const uint8_t *rgbaPixels,
                                            uint32_t widthPx,
                                            uint32_t heightPx,
                                            size_t bytesPerRow);

/// Encodes `buf`'s current frame into a compact PNG NSData for overlay transport.
NSData * _Nullable HUDRendererEncodePNG(HUDRenderTargetBuffer *buf);

NS_ASSUME_NONNULL_END
