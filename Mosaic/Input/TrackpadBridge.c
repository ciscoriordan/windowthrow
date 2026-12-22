#include "TrackpadBridge.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <math.h>
#include <stdbool.h>

typedef const void *Device;
typedef struct { float x, y; } Pair;
typedef struct { Pair position, velocity; } Vector;

// Layout of a contact frame in MultitouchSupport on macOS 26 and 27.
// Keep this ABI confined to the bridge. The application handles only frame summaries.
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t path, state, finger, hand;
    Vector normalized;
    float pressure;
    int32_t reserved;
    float angle, major, minor;
    Vector absolute;
    int32_t reserved2, reserved3;
    float density;
} Contact;
_Static_assert(sizeof(Contact) == 96, "Unexpected contact stride");

typedef void (*NativeCallback)(Device, const Contact *, int, double, int);
static CFArrayRef (*createDevices)(void);
static bool (*isBuiltIn)(Device);
static int (*getFamilyID)(Device, int *);
static int (*getDeviceID)(Device, uint64_t *);
static void (*registerFrame)(Device, NativeCallback);
static void (*unregisterFrame)(Device, NativeCallback);
static int (*startDevice)(Device, int);
static int (*stopDevice)(Device);
static MosaicFrameCallback sink;
static CFMutableDictionaryRef tracked;
static unsigned generation;

static bool loadFramework(void) {
    static bool available;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *framework = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
                                 RTLD_LOCAL | RTLD_LAZY);
        if (!framework) return;
        createDevices = dlsym(framework, "MTDeviceCreateList");
        isBuiltIn = dlsym(framework, "MTDeviceIsBuiltIn");
        getFamilyID = dlsym(framework, "MTDeviceGetFamilyID");
        getDeviceID = dlsym(framework, "MTDeviceGetDeviceID");
        registerFrame = dlsym(framework, "MTRegisterContactFrameCallback");
        unregisterFrame = dlsym(framework, "MTUnregisterContactFrameCallback");
        startDevice = dlsym(framework, "MTDeviceStart");
        stopDevice = dlsym(framework, "MTDeviceStop");
        available = createDevices && isBuiltIn && getFamilyID && getDeviceID && registerFrame
            && unregisterFrame && startDevice && stopDevice;
    });
    return available;
}

static void onFrame(Device device, const Contact *touches, int count, double timestamp, int frame) {
    if (count < 0 || count > 32) return;
    double x = 0, y = 0, squares = 0;
    uint64_t contacts = 0;
    int32_t fingers = 0;
    for (int index = 0; touches && index < count; index++) {
        const Contact *touch = &touches[index];
        if (touch->state != 3 && touch->state != 4) continue;
        double px = touch->normalized.position.x * 1.35;
        double py = touch->normalized.position.y;
        if (!isfinite(px) || !isfinite(py)) continue;
        fingers++;
        // An order-independent fingerprint distinguishes a changing set of contacts.
        uint64_t path = (uint32_t)touch->path;
        contacts += path * (path + 31);
        x += px;
        y += py;
        squares += px * px + py * py;
    }
    if (fingers) {
        x /= fingers;
        y /= fingers;
        squares /= fingers;
    }
    double radius = sqrt(fmax(0, squares - x * x - y * y));
    uint64_t deviceID;
    if (getDeviceID(device, &deviceID) != 0) return;
    unsigned frameGeneration = __atomic_load_n(&generation, __ATOMIC_RELAXED);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (sink && frameGeneration == __atomic_load_n(&generation, __ATOMIC_RELAXED))
            sink(deviceID, fingers, contacts, x, y, radius, timestamp);
    });
}

static CFNumberRef number(uint64_t value) {
    return CFNumberCreate(NULL, kCFNumberSInt64Type, &value);
}

static void stopTracking(Device device) {
    unregisterFrame(device, onFrame);
    stopDevice(device);
}

static bool isTrackpad(Device device) {
    if (isBuiltIn(device)) return true;
    int family;
    if (getFamilyID(device, &family) != 0) return false;
    // Magic Mouse devices also appear in MultitouchSupport's device list.
    return family != 112 && family != 113 && family != 218;
}

int MosaicRefreshTrackpads(MosaicFrameCallback callback) {
    if (!loadFramework()) return -1;
    if (!tracked)
        tracked = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    sink = callback;
    CFArrayRef devices = createDevices();
    if (!devices) return (int)CFDictionaryGetCount(tracked);
    CFMutableSetRef seen = CFSetCreateMutable(NULL, 0, &kCFTypeSetCallBacks);
    for (CFIndex i = 0; i < CFArrayGetCount(devices); i++) {
        Device device = CFArrayGetValueAtIndex(devices, i);
        uint64_t id;
        if (!isTrackpad(device) || getDeviceID(device, &id) != 0) continue;
        CFNumberRef key = number(id);
        CFSetAddValue(seen, key);
        if (!CFDictionaryContainsKey(tracked, key)) {
            registerFrame(device, onFrame);
            if (startDevice(device, 0) == 0) CFDictionarySetValue(tracked, key, device);
            else unregisterFrame(device, onFrame);
        }
        CFRelease(key);
    }
    CFIndex count = CFDictionaryGetCount(tracked);
    if (count > 0) {
        const void *keys[count];
        CFDictionaryGetKeysAndValues(tracked, keys, NULL);
        for (CFIndex i = 0; i < count; i++) {
            if (CFSetContainsValue(seen, keys[i])) continue;
            stopTracking(CFDictionaryGetValue(tracked, keys[i]));
            CFDictionaryRemoveValue(tracked, keys[i]);
        }
    }
    CFRelease(seen);
    CFRelease(devices);
    return (int)CFDictionaryGetCount(tracked);
}

static void stopEntry(const void *key, const void *value, void *context) {
    stopTracking(value);
}

void MosaicStopTrackpads(void) {
    sink = NULL;
    __atomic_add_fetch(&generation, 1, __ATOMIC_RELAXED);
    if (!tracked) return;
    CFDictionaryApplyFunction(tracked, stopEntry, NULL);
    CFRelease(tracked);
    tracked = NULL;
}
