#import <AppKit/AppKit.h>
#import <Sparkle/Sparkle.h>

@interface Probe : NSObject <SPUUpdaterDelegate>
@property BOOL completed;
@property BOOL found;
@end
@implementation Probe
- (void)updater:(SPUUpdater *)updater didFindValidUpdate:(SUAppcastItem *)item {
    (void)updater;
    self.found = YES;
    printf("VALID_UPDATE %s\n", item.versionString.UTF8String);
}
- (void)updater:(SPUUpdater *)updater didFinishUpdateCycleForUpdateCheck:(SPUUpdateCheck)check error:(NSError *)error {
    (void)updater; (void)check;
    printf("CHECK_FINISHED found=%d error=%ld\n", self.found, (long)error.code);
    self.completed = YES;
}
@end
int main(int argc, char **argv) {
    if (argc != 2) return 2;
    @autoreleasepool {
        [NSApplication sharedApplication];
        Probe *probe = [Probe new];
        SPUStandardUpdaterController *controller =
            [[SPUStandardUpdaterController alloc] initWithStartingUpdater:NO updaterDelegate:probe userDriverDelegate:nil];
        NSError *error = nil;
        if (![controller.updater startUpdater:&error]) {
            fprintf(stderr, "START_FAILURE %s\n", error.localizedDescription.UTF8String);
            return 3;
        }
        if (controller.updater.automaticallyChecksForUpdates ||
            controller.updater.automaticallyDownloadsUpdates) return 4;
        // The real Sparkle check API, not a mock or a feed parser.
        [controller.updater checkForUpdateInformation];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:20];
        while (!probe.completed && [deadline timeIntervalSinceNow] > 0) {
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
        BOOL expected = strcmp(argv[1], "found") == 0;
        return probe.completed && probe.found == expected ? 0 : 5;
    }
}
