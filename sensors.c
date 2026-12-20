// Readings that have no public Swift API: CPU temperature (through the HID
// sensor services Apple Silicon Macs expose) and the "responsible" app of a process.

#include <stdint.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/hidsystem/IOHIDServiceClient.h>
#include <IOKit/hidsystem/IOHIDEventSystemClient.h>
#include "sensors.h"

typedef struct __IOHIDEvent *IOHIDEventRef;
extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef match);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timestamp);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);
extern int responsibility_get_pid_responsible_for_pid(int pid);

enum { kTemperatureEvent = 15, kTemperatureField = 15 << 16 };

// The "tdie" sensors sit on the CPU die. They are looked up once and kept.
static CFMutableArrayRef dieSensors = NULL;

static void loadSensors(void) {
    dieSensors = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);

    int page = 0xff00, usage = 5;   // Apple vendor page, temperature sensor
    CFNumberRef pageNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
    CFNumberRef usageNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
    const void *keys[] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
    const void *values[] = { pageNumber, usageNumber };
    CFDictionaryRef match = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(pageNumber);
    CFRelease(usageNumber);

    // The client is kept for the life of the app: the services belong to it.
    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (client) {
        IOHIDEventSystemClientSetMatching(client, match);
        CFArrayRef services = IOHIDEventSystemClientCopyServices(client);
        if (services) {
            for (CFIndex i = 0; i < CFArrayGetCount(services); i++) {
                IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
                CFStringRef name = IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
                if (name) {
                    if (CFGetTypeID(name) == CFStringGetTypeID()
                        && CFStringFind(name, CFSTR("tdie"), 0).location != kCFNotFound) {
                        CFArrayAppendValue(dieSensors, service);
                    }
                    CFRelease(name);
                }
            }
            CFRelease(services);
        }
    }
    CFRelease(match);
}

double ms_cpu_temperature(void) {
    if (!dieSensors) loadSensors();
    double hottest = -1;
    for (CFIndex i = 0; i < CFArrayGetCount(dieSensors); i++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(dieSensors, i);
        IOHIDEventRef event = IOHIDServiceClientCopyEvent(service, kTemperatureEvent, 0, 0);
        if (!event) continue;
        double value = IOHIDEventGetFloatValue(event, kTemperatureField);
        if (value > hottest && value < 150) hottest = value;
        CFRelease(event);
    }
    return hottest;
}

int ms_responsible_pid(int pid) {
    return responsibility_get_pid_responsible_for_pid(pid);
}
