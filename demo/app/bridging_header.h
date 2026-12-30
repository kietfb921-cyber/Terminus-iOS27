#import <Foundation/Foundation.h>

// UI phases reported to SwiftUI. Keep in sync with content_view.swift.
typedef NS_ENUM(NSInteger, DemoPhase) {
    DemoPhaseIdle = 0,
    DemoPhaseKASLR = 1,
    DemoPhaseExploit = 2,
    DemoPhaseFind = 3,
    DemoPhaseRemoteCall = 4,   // remotecall'ing... (1/3)
    DemoPhaseDone = 5,
    DemoPhaseFailed = 6,
    DemoPhaseRemoteCall2 = 7,  // remotecall'ing... (2/3)
    DemoPhaseRemoteCall3 = 8,  // remotecall'ing... (3/3)
    DemoPhaseWarmReady = 9,
    DemoPhaseHiding = 10,
    DemoPhaseRespringing = 11,
};

typedef void (^DemoStatusBlock)(DemoPhase phase, NSString *status);
typedef void (^DemoLogBlock)(NSString *line);
typedef void (^DemoDoneBlock)(BOOL ok, NSString *summary);

void RemoteCallRun(void (^phase)(DemoPhase phase));
void KRWSelfTestRun(void (^completion)(BOOL passed));
void RCGetPIDSelfTestRun(void (^completion)(BOOL passed));

void DemoWarmup(DemoStatusBlock onStatus, DemoLogBlock onLog);
void DemoShowOverlay(DemoStatusBlock onStatus,
                     DemoLogBlock onLog,
                     DemoDoneBlock completion);
void DemoHideOverlay(DemoStatusBlock onStatus,
                     DemoLogBlock onLog,
                     DemoDoneBlock completion);
void DemoRespringSpringBoard(DemoStatusBlock onStatus,
                             DemoLogBlock onLog,
                             DemoDoneBlock completion);
void DemoStopForBackground(dispatch_block_t completion);
