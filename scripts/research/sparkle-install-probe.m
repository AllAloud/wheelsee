#import <AppKit/AppKit.h>
#import <Sparkle/Sparkle.h>
#include <stdlib.h>
#ifndef PROBE_BUILD
#error PROBE_BUILD must be specified
#endif

static NSString *basePath;
static void marker(NSString *name, NSString *contents) {
    NSError *error = nil;
    if (![contents writeToFile:[basePath stringByAppendingPathComponent:name]
                   atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
        fprintf(stderr, "Marker error: %s\n", error.localizedDescription.UTF8String);
        exit(9);
    }
}

@interface Driver : NSObject <SPUUserDriver, SPUUpdaterDelegate, NSApplicationDelegate>
@end
@implementation Driver
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    (void)sender;
    marker(@"old-disarmed-before-termination", @"1");
    return NSTerminateNow;
}
- (void)showUpdatePermissionRequest:(SPUUpdatePermissionRequest *)request
                                reply:(void (^)(SUUpdatePermissionResponse *))reply {
    (void)request;
    reply([[SUUpdatePermissionResponse alloc] initWithAutomaticUpdateChecks:NO
                                                  sendSystemProfile:NO]);
}
- (void)showUserInitiatedUpdateCheckWithCancellation:(void (^)(void))cancellation {
    (void)cancellation;
}
- (void)showUpdateFoundWithAppcastItem:(SUAppcastItem *)item
                               state:(SPUUserUpdateState *)state
                               reply:(void (^)(SPUUserUpdateChoice))reply {
    (void)state;
    if (![item.versionString isEqualToString:@"6"] ||
        ![item.fileURL.host isEqualToString:@"localhost"] ||
        ![item.fileURL.path isEqualToString:@"/Fixture.zip"] ||
        item.informationOnlyUpdate) {
        marker(@"unexpected-item", @"1");
        reply(SPUUserUpdateChoiceSkip);
        return;
    }
    marker(@"selected", item.versionString);
    if ([[NSFileManager defaultManager] fileExistsAtPath:[basePath stringByAppendingPathComponent:@"dismiss-request"]]) {
        marker(@"dismiss-selected", @"1");
        reply(SPUUserUpdateChoiceDismiss);
        return;
    }
    reply(SPUUserUpdateChoiceInstall);
}
- (void)updater:(SPUUpdater *)updater didFinishUpdateCycleForUpdateCheck:(SPUUpdateCheck)check error:(NSError *)error {
    (void)updater;
    (void)check;
    (void)error;
    if ([[NSFileManager defaultManager] fileExistsAtPath:[basePath stringByAppendingPathComponent:@"dismiss-selected"]]) {
        marker(@"dismiss-finished", @"1");
        [NSApp terminate:nil];
    }
}
- (void)showUpdateReleaseNotesWithDownloadData:(SPUDownloadData *)data { (void)data; }
- (void)showUpdateReleaseNotesFailedToDownloadWithError:(NSError *)error { (void)error; }
- (void)showUpdateNotFoundWithError:(NSError *)error acknowledgement:(void (^)(void))ack {
    marker(@"update-failed", [NSString stringWithFormat:@"%ld %@", (long)error.code, error.localizedDescription]);
    ack();
    [NSApp terminate:nil];
}
- (void)showUpdaterError:(NSError *)error acknowledgement:(void (^)(void))ack {
    marker(@"update-failed", [NSString stringWithFormat:@"%ld %@", (long)error.code, error.localizedDescription]);
    ack();
    [NSApp terminate:nil];
}
- (void)showDownloadInitiatedWithCancellation:(void (^)(void))cancellation { (void)cancellation; }
- (void)showDownloadDidReceiveExpectedContentLength:(uint64_t)length { (void)length; }
- (void)showDownloadDidReceiveDataOfLength:(uint64_t)length { (void)length; }
- (void)showDownloadDidStartExtractingUpdate { marker(@"extraction-started", @"1"); }
- (void)showExtractionReceivedProgress:(double)progress { (void)progress; }
- (void)showReadyToInstallAndRelaunch:(void (^)(SPUUserUpdateChoice))reply {
    marker(@"ready", @"1");
    reply(SPUUserUpdateChoiceInstall);
}
- (void)showInstallingUpdateWithApplicationTerminated:(BOOL)terminated
                          retryTerminatingApplication:(void (^)(void))retry {
    (void)terminated; (void)retry;
}
- (void)showUpdateInstalledAndRelaunched:(BOOL)relaunched acknowledgement:(void (^)(void))ack {
    (void)relaunched;
    ack();
}
- (void)dismissUpdateInstallation {}
@end

int main(void) {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *path = bundle.bundlePath;
        basePath = [path stringByDeletingLastPathComponent];
        // Both binaries are deliberately incapable of installing anything if
        // launched outside this script's uniquely named disposable directory.
        if (![basePath.lastPathComponent hasPrefix:@"wheelsee-install-probe."] ||
            ![bundle.bundleIdentifier hasPrefix:@"org.allaloud.wheelsee.install-probe."] ||
            ![path.lastPathComponent isEqualToString:@"DisposableWheelSeeUpdateProbe.app"]) return 2;
        if (PROBE_BUILD == 6) {
            marker(@"new-relaunched", bundle.infoDictionary[@"CFBundleVersion"]);
            return 0;
        }
        [NSApplication sharedApplication];
        Driver *driver = [Driver new];
        NSApp.delegate = driver;
        SPUUpdater *updater = [[SPUUpdater alloc] initWithHostBundle:bundle
            applicationBundle:bundle userDriver:driver delegate:driver];
        NSError *error = nil;
        if (![updater startUpdater:&error]) {
            marker(@"update-failed", error.localizedDescription);
            return 3;
        }
        if (updater.automaticallyChecksForUpdates || updater.automaticallyDownloadsUpdates) return 4;
        [updater checkForUpdates];
        [NSApp run];
        // Keep updater and driver alive through the entire run loop.
        (void)updater;
        return 0;
    }
}
