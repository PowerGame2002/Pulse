// Temperature, voltage and current sensors through the IOHID event system.
// This is how Apple silicon Macs expose their thermal sensors; the SMC keys
// there are undocumented and change with every chip generation.
//
// The IOHIDEventSystemClient API is exported by IOKit but not declared in the
// public headers, so the symbols are resolved at runtime with dlsym. If any
// symbol is missing the functions simply return NULL.

#include "CPulseSystem.h"

#include <dlfcn.h>
#include <stdbool.h>

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;

typedef IOHIDEventSystemClientRef (*CreateFn)(CFAllocatorRef);
typedef int (*SetMatchingFn)(IOHIDEventSystemClientRef, CFDictionaryRef);
typedef CFArrayRef (*CopyServicesFn)(IOHIDEventSystemClientRef);
typedef IOHIDEventRef (*CopyEventFn)(IOHIDServiceClientRef, int64_t, int32_t, int64_t);
typedef CFTypeRef (*CopyPropertyFn)(IOHIDServiceClientRef, CFStringRef);
typedef double (*GetFloatFn)(IOHIDEventRef, int32_t);

enum {
    kHIDPageAppleVendor            = 0xff00,
    kHIDUsageTemperatureSensor     = 0x0005,
    kHIDPageAppleVendorPowerSensor = 0xff08,
    kHIDUsagePowerCurrent          = 0x0002,
    kHIDUsagePowerVoltage          = 0x0003,
    kIOHIDEventTypeTemperature     = 15,
    kIOHIDEventTypePower           = 25,
};

static struct {
    bool loaded;
    bool available;
    CreateFn create;
    SetMatchingFn setMatching;
    CopyServicesFn copyServices;
    CopyEventFn copyEvent;
    CopyPropertyFn copyProperty;
    GetFloatFn getFloat;
} hid;

static bool hid_load(void) {
    if (hid.loaded) {
        return hid.available;
    }
    hid.loaded = true;
    void *handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
    if (handle == NULL) {
        return false;
    }
    hid.create = (CreateFn)dlsym(handle, "IOHIDEventSystemClientCreate");
    hid.setMatching = (SetMatchingFn)dlsym(handle, "IOHIDEventSystemClientSetMatching");
    hid.copyServices = (CopyServicesFn)dlsym(handle, "IOHIDEventSystemClientCopyServices");
    hid.copyEvent = (CopyEventFn)dlsym(handle, "IOHIDServiceClientCopyEvent");
    hid.copyProperty = (CopyPropertyFn)dlsym(handle, "IOHIDServiceClientCopyProperty");
    hid.getFloat = (GetFloatFn)dlsym(handle, "IOHIDEventGetFloatValue");
    hid.available = hid.create && hid.setMatching && hid.copyServices &&
                    hid.copyEvent && hid.copyProperty && hid.getFloat;
    return hid.available;
}

static CFDictionaryRef make_matching(int page, int usage) {
    CFNumberRef pageNum = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
    CFNumberRef usageNum = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
    const void *keys[] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
    const void *values[] = { pageNum, usageNum };
    CFDictionaryRef dict = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 2,
                                              &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);
    CFRelease(pageNum);
    CFRelease(usageNum);
    return dict;
}

/// Reads every service matching page/usage and appends {name, value, usage}
/// dictionaries to `out`.
static void hid_collect(CFMutableArrayRef out, int page, int usage, int64_t eventType, double scale) {
    IOHIDEventSystemClientRef client = hid.create(kCFAllocatorDefault);
    if (client == NULL) {
        return;
    }
    CFDictionaryRef matching = make_matching(page, usage);
    hid.setMatching(client, matching);
    CFRelease(matching);

    CFArrayRef services = hid.copyServices(client);
    if (services != NULL) {
        CFIndex count = CFArrayGetCount(services);
        for (CFIndex i = 0; i < count; i++) {
            IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
            if (service == NULL) {
                continue;
            }
            CFTypeRef name = hid.copyProperty(service, CFSTR("Product"));
            if (name == NULL || CFGetTypeID(name) != CFStringGetTypeID()) {
                if (name != NULL) {
                    CFRelease(name);
                }
                continue;
            }
            IOHIDEventRef event = hid.copyEvent(service, eventType, 0, 0);
            if (event == NULL) {
                CFRelease(name);
                continue;
            }
            double value = hid.getFloat(event, (int32_t)(eventType << 16)) * scale;
            CFRelease((CFTypeRef)event);

            CFNumberRef valueNum = CFNumberCreate(kCFAllocatorDefault, kCFNumberDoubleType, &value);
            CFNumberRef usageNum = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
            const void *keys[] = { CFSTR("name"), CFSTR("value"), CFSTR("usage") };
            const void *values[] = { name, valueNum, usageNum };
            CFDictionaryRef entry = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 3,
                                                       &kCFTypeDictionaryKeyCallBacks,
                                                       &kCFTypeDictionaryValueCallBacks);
            CFArrayAppendValue(out, entry);
            CFRelease(entry);
            CFRelease(valueNum);
            CFRelease(usageNum);
            CFRelease(name);
        }
        CFRelease(services);
    }
    CFRelease((CFTypeRef)client);
}

CFArrayRef pulse_hid_copy_temperatures(void) {
    if (!hid_load()) {
        return NULL;
    }
    CFMutableArrayRef out = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    hid_collect(out, kHIDPageAppleVendor, kHIDUsageTemperatureSensor, kIOHIDEventTypeTemperature, 1.0);
    return out;
}

CFArrayRef pulse_hid_copy_power_sensors(void) {
    if (!hid_load()) {
        return NULL;
    }
    CFMutableArrayRef out = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    // The PMU reports millivolts and milliamps.
    hid_collect(out, kHIDPageAppleVendorPowerSensor, kHIDUsagePowerVoltage, kIOHIDEventTypePower, 0.001);
    hid_collect(out, kHIDPageAppleVendorPowerSensor, kHIDUsagePowerCurrent, kIOHIDEventTypePower, 0.001);
    return out;
}
