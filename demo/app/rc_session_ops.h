#import <Foundation/Foundation.h>
#import <stdint.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    void *ctx;
    uint64_t (*nsClass)(void *ctx, const char *name, NSError * _Nullable * _Nullable error);
    uint64_t (*sel)(void *ctx, const char *name);
    BOOL (*sendMsg)(void *ctx,
                    uint64_t receiver,
                    const char *selector,
                    unsigned argCount,
                    uint64_t a0,
                    uint64_t a1,
                    uint64_t a2,
                    uint64_t a3,
                    uint64_t * _Nullable result,
                    NSError * _Nullable * _Nullable error);
    BOOL (*callFn)(void *ctx,
                   uint64_t localFnAddr,
                   unsigned argCount,
                   const uint64_t * _Nullable args,
                   uint64_t * _Nullable result,
                   NSError * _Nullable * _Nullable error);
    BOOL (*phasePause)(void *ctx,
                       NSString *label,
                       NSError * _Nullable * _Nullable error);
} RCSpringBoardSessionOps;

typedef BOOL (^RCSpringBoardSessionBlock)(const RCSpringBoardSessionOps *ops,
                                          NSError * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END
