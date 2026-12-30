#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs the RemoteCall overlay demo against SpringBoard.
/// stage 0 = finding SpringBoard, 1 = session established (calls starting).
/// Returns 0 on success.
int rc_run(void (^ _Nullable progress)(NSInteger stage));

/// Hides and detaches all injected overlay windows in SpringBoard.
/// Returns >= 0 (number of windows hidden) on success, or -1 on error.
int rc_hide_overlay(void (^ _Nullable progress)(NSInteger stage));

/// Cleanly restores KRW state via `preReplyCleanup` before replying to
/// SpringBoard with `_exit(0)` to trigger a fast respring.
int rc_respring(void (^ _Nullable preReplyCleanup)(void));

BOOL rc_session_unsafe(void);

NS_ASSUME_NONNULL_END
