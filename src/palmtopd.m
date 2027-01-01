// palmtopd: the Mac side of Palmtop VNC that needs compiled code.
//   palmtopd display WIDTH HEIGHT   make a 2x virtual display of that many points, mirror every
//                                   other display onto it, keep it until the process is ended
//                                   or the MacBook's lid is opened
//   palmtopd setmode WIDTH HEIGHT   put the display that offers a WIDTHxHEIGHT 2x mode into it
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/IOMessage.h>
#import <IOKit/pwr_mgt/IOPM.h>

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(NSUInteger)width height:(NSUInteger)height refreshRate:(double)refreshRate;
@end
@interface CGVirtualDisplaySettings : NSObject
@property (nonatomic) unsigned int hiDPI;
@property (nonatomic, strong) NSArray *modes;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property (nonatomic, strong) NSString *name;
@property (nonatomic) unsigned int maxPixelsWide;
@property (nonatomic) unsigned int maxPixelsHigh;
@property (nonatomic) CGSize sizeInMillimeters;
@property (nonatomic) unsigned int vendorID;
@property (nonatomic) unsigned int productID;
@property (nonatomic) unsigned int serialNum;
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, copy) void (^terminationHandler)(id, id);
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property (readonly, nonatomic) CGDirectDisplayID displayID;
@end

static BOOL is(CGDisplayModeRef m, size_t w, size_t h) {
    return m && CGDisplayModeGetWidth(m) == w && CGDisplayModeGetHeight(m) == h &&
           CGDisplayModeGetPixelWidth(m) == w * 2 && CGDisplayModeGetPixelHeight(m) == h * 2;
}

// macOS may open a new screen shape at 1x (tiny text). CGDisplaySetDisplayMode only lasts while the
// calling process lives, so the mode is set with a permanent configuration.
static int set2x(size_t w, size_t h) {
    NSDictionary *opts = @{(__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES};
    CGDirectDisplayID ids[16]; uint32_t n = 0;
    CGGetOnlineDisplayList(16, ids, &n);
    for (uint32_t i = 0; i < n; i++) {
        CFArrayRef modes = CGDisplayCopyAllDisplayModes(ids[i], (__bridge CFDictionaryRef)opts);
        if (!modes) continue;
        for (CFIndex k = 0; k < CFArrayGetCount(modes); k++) {
            CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(modes, k);
            if (!is(m, w, h)) continue;
            CGDisplayModeRef cur = CGDisplayCopyDisplayMode(ids[i]);
            BOOL same = is(cur, w, h); if (cur) CGDisplayModeRelease(cur);
            if (same) { printf("display %u already %zux%zu 2x\n", ids[i], w, h); CFRelease(modes); return 0; }
            CGDisplayConfigRef cfg; CGError e = CGBeginDisplayConfiguration(&cfg);
            if (e == kCGErrorSuccess) {
                e = CGConfigureDisplayWithDisplayMode(cfg, ids[i], m, NULL);
                if (e == kCGErrorSuccess) e = CGCompleteDisplayConfiguration(cfg, kCGConfigurePermanently);
                else CGCancelDisplayConfiguration(cfg);
            }
            CGDisplayModeRef now = CGDisplayCopyDisplayMode(ids[i]);
            BOOL ok = e == kCGErrorSuccess && is(now, w, h); if (now) CGDisplayModeRelease(now);
            printf("display %u set %zux%zu 2x rc=%d ok=%d\n", ids[i], w, h, e, ok);
            CFRelease(modes); return ok ? 0 : 1;
        }
        CFRelease(modes);
    }
    printf("no display offers %zux%zu 2x\n", w, h);
    return 2;
}

// Somebody who opens the lid wants the MacBook's own screen, now. The display ends itself the moment
// the kernel reports the lid going from shut to open; waiting for watch.sh to notice would leave the
// real screen mirroring a phone shape for seconds.
static int lidShut = -1;   // -1: no lid (a desktop Mac)
static int readLid(void) {
    io_service_t pm = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
    if (!pm) return -1;
    CFTypeRef v = IORegistryEntryCreateCFProperty(pm, CFSTR("AppleClamshellState"), kCFAllocatorDefault, 0);
    IOObjectRelease(pm);
    int r = v && CFGetTypeID(v) == CFBooleanGetTypeID() ? (CFBooleanGetValue(v) ? 1 : 0) : -1;
    if (v) CFRelease(v);
    return r;
}
static void lidChanged(void *ctx, io_service_t s, natural_t type, void *arg) {
    if (type != kIOPMMessageClamshellStateChange) return;
    int now = ((uintptr_t)arg & kClamshellStateBit) ? 1 : 0;
    if (lidShut == 1 && now == 0) { printf("lid opened, display let go\n"); fflush(stdout); exit(0); }
    lidShut = now;
}
static void watchLid(void) {
    static io_object_t note;
    lidShut = readLid();
    if (lidShut < 0) return;
    io_service_t pm = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
    IONotificationPortRef port = IONotificationPortCreate(kIOMainPortDefault);
    IONotificationPortSetDispatchQueue(port, dispatch_get_main_queue());
    kern_return_t e = IOServiceAddInterestNotification(port, pm, kIOGeneralInterest, lidChanged, NULL, &note);
    if (e) { printf("lid notification failed: %x\n", e); fflush(stdout); }
    IOObjectRelease(pm);
}

static int vdisplay(unsigned int w, unsigned int h) {
    CGVirtualDisplayDescriptor *d = [[CGVirtualDisplayDescriptor alloc] init];
    d.name = @"Palmtop";
    d.maxPixelsWide = w * 2;
    d.maxPixelsHigh = h * 2;
    d.sizeInMillimeters = CGSizeMake(w * 0.2, h * 0.2);
    d.vendorID = 0x5350;
    d.productID = 0x5048;
    d.queue = dispatch_get_main_queue();
    d.terminationHandler = ^(id a, id b) { exit(0); };
    // A display left behind by a killed instance keeps its identity busy, so walk the serial
    // number until creation succeeds. The size is part of it: saved settings are kept per size.
    CGVirtualDisplay *vd = nil;
    for (unsigned int i = 0; i < 20 && !vd; i++) {
        d.serialNum = w * 10000 + h + i * 100000000u;
        vd = [[CGVirtualDisplay alloc] initWithDescriptor:d];
    }
    if (!vd) { fprintf(stderr, "create failed\n"); return 1; }
    CGVirtualDisplaySettings *s = [[CGVirtualDisplaySettings alloc] init];
    s.hiDPI = 1;
    s.modes = @[[[CGVirtualDisplayMode alloc] initWithWidth:w height:h refreshRate:60]];
    if (![vd applySettings:s]) { fprintf(stderr, "applySettings failed\n"); return 1; }
    CGDirectDisplayID vid = vd.displayID;
    printf("created display %u (%ux%u pt)\n", vid, w, h); fflush(stdout);
    watchLid();

    // Give WindowServer a moment, then mirror all other displays onto ours. The configuration is
    // for this session only: when the process ends the display goes and macOS puts the rest back.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        CGDirectDisplayID ids[16]; uint32_t n = 0;
        CGGetOnlineDisplayList(16, ids, &n);
        CGDisplayConfigRef cfg;
        if (CGBeginDisplayConfiguration(&cfg) == kCGErrorSuccess) {
            CGConfigureDisplayOrigin(cfg, vid, 0, 0);
            for (uint32_t i = 0; i < n; i++)
                if (ids[i] != vid) CGConfigureDisplayMirrorOfDisplay(cfg, ids[i], vid);
            CGError e = CGCompleteDisplayConfiguration(cfg, kCGConfigureForSession);
            printf("mirror config: %d (displays online: %u)\n", e, n); fflush(stdout);
        }
    });
    dispatch_source_t term = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
    signal(SIGTERM, SIG_IGN);
    dispatch_source_set_event_handler(term, ^{ exit(0); });
    dispatch_resume(term);
    [[NSRunLoop mainRunLoop] run];
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc == 4) {
            int w = atoi(argv[2]), h = atoi(argv[3]);
            if (w < 320 || h < 320 || w > 4000 || h > 4000) { fprintf(stderr, "bad size\n"); return 2; }
            if (!strcmp(argv[1], "display")) return vdisplay((unsigned int)w, (unsigned int)h);
            if (!strcmp(argv[1], "setmode")) return set2x((size_t)w, (size_t)h);
        }
        if (argc == 2 && !strcmp(argv[1], "session")) {
            // Is this login session the one on the Mac's real screen? A session macOS makes for a remote
            // login while another account holds the screen is not, and virtual displays never attach to it.
            CFDictionaryRef d = CGSessionCopyCurrentDictionary();
            int on = 1;
            if (d) {
                CFBooleanRef v = CFDictionaryGetValue(d, kCGSessionOnConsoleKey);
                if (v) on = CFBooleanGetValue(v) ? 1 : 0;
                CFRelease(d);
            }   // no session dictionary (ssh, a daemon): unknown, so say nothing is wrong
            printf("console=%d\n", on);
            return 0;
        }
        fprintf(stderr, "usage: palmtopd display|setmode WIDTH HEIGHT | session\n");
        return 2;
    }
}
