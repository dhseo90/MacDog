#import "MacDogPowerUIBridge.h"

#import <CoreFoundation/CoreFoundation.h>
#import <IOKit/IOCFPlugIn.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/storage/IOStorageProtocolCharacteristics.h>
#import <IOKit/storage/ata/ATASMARTLib.h>
#import <IOKit/storage/nvme/NVMeSMARTLibExternal.h>
#import <string.h>

static BOOL MDIsAllowedExternalInterconnect(io_registry_entry_t entry, BOOL *sawDisallowed) {
    CFTypeRef protoRef = IORegistryEntryCreateCFProperty(
        entry,
        CFSTR(kIOPropertyProtocolCharacteristicsKey),
        kCFAllocatorDefault,
        0
    );
    if (!protoRef) {
        return NO;
    }

    BOOL allowed = NO;
    if (CFGetTypeID(protoRef) == CFDictionaryGetTypeID()) {
        NSDictionary *proto = (__bridge NSDictionary *)protoRef;
        NSString *location = proto[@kIOPropertyPhysicalInterconnectLocationKey];
        NSString *interconnect = proto[@kIOPropertyPhysicalInterconnectTypeKey];

        if ([location isKindOfClass:[NSString class]] &&
            [location isEqualToString:@kIOPropertyInternalKey]) {
            *sawDisallowed = YES;
        } else if ([interconnect isKindOfClass:[NSString class]]) {
            if ([interconnect isEqualToString:@kIOPropertyPhysicalInterconnectTypeUSB] ||
                [interconnect isEqualToString:@"Virtual Interface"]) {
                *sawDisallowed = YES;
            } else if ([interconnect isEqualToString:@kIOPropertyPhysicalInterconnectTypePCI] ||
                       [interconnect isEqualToString:@"PCI-Express"] ||
                       [interconnect isEqualToString:@"Thunderbolt"] ||
                       [interconnect isEqualToString:@"NVMe"] ||
                       [interconnect isEqualToString:@kIOPropertyPhysicalInterconnectTypeSerialATA] ||
                       [interconnect isEqualToString:@"SATA"]) {
                if (![location isKindOfClass:[NSString class]] ||
                    [location isEqualToString:@kIOPropertyExternalKey]) {
                    allowed = YES;
                }
            }
        }
    }

    CFRelease(protoRef);
    return allowed;
}

static BOOL MDEntryHasBooleanProperty(io_registry_entry_t entry, CFStringRef key) {
    CFTypeRef ref = IORegistryEntryCreateCFProperty(entry, key, kCFAllocatorDefault, 0);
    if (!ref) {
        return NO;
    }
    BOOL result = (CFGetTypeID(ref) == CFBooleanGetTypeID() && CFBooleanGetValue((CFBooleanRef)ref));
    CFRelease(ref);
    return result;
}

static BOOL MDReadNVMeSmartFromService(io_service_t service, MDExternalSmartRawReading *outReading) {
    IOCFPlugInInterface **plugInInterface = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(
        service,
        kIONVMeSMARTUserClientTypeID,
        kIOCFPlugInInterfaceID,
        &plugInInterface,
        &score
    );
    if (kr != KERN_SUCCESS || plugInInterface == NULL) {
        return NO;
    }

    IONVMeSMARTInterface **smartInterface = NULL;
    HRESULT hres = (*plugInInterface)->QueryInterface(
        plugInInterface,
        CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID),
        (LPVOID *)&smartInterface
    );

    BOOL success = NO;
    if (hres == S_OK && smartInterface != NULL) {
        NVMeSMARTData nvmeData;
        memset(&nvmeData, 0, sizeof(nvmeData));
        IOReturn ioRes = (*smartInterface)->SMARTReadData(smartInterface, &nvmeData);
        if (ioRes == kIOReturnSuccess) {
            memset(outReading, 0, sizeof(*outReading));
            outReading->protocol = MDExternalSmartProtocolNVMe;
            outReading->ataThresholdExceeded = NO;
            outReading->rawDataLength = (uint32_t)sizeof(nvmeData);
            memcpy(outReading->rawData, &nvmeData, sizeof(nvmeData));
            success = YES;
        }
        (*smartInterface)->Release(smartInterface);
    }

    IODestroyPlugInInterface(plugInInterface);
    return success;
}

static BOOL MDReadATASmartFromService(io_service_t service, MDExternalSmartRawReading *outReading) {
    IOCFPlugInInterface **plugInInterface = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(
        service,
        kIOATASMARTUserClientTypeID,
        kIOCFPlugInInterfaceID,
        &plugInInterface,
        &score
    );
    if (kr != KERN_SUCCESS || plugInInterface == NULL) {
        return NO;
    }

    IOATASMARTInterface **smartInterface = NULL;
    HRESULT hres = (*plugInInterface)->QueryInterface(
        plugInInterface,
        CFUUIDGetUUIDBytes(kIOATASMARTInterfaceID),
        (LPVOID *)&smartInterface
    );

    BOOL success = NO;
    if (hres == S_OK && smartInterface != NULL) {
        Boolean exceeded = false;
        (void)(*smartInterface)->SMARTEnableDisableOperations(smartInterface, true);
        IOReturn statusRes = (*smartInterface)->SMARTReturnStatus(smartInterface, &exceeded);

        ATASMARTData ataData;
        memset(&ataData, 0, sizeof(ataData));
        IOReturn readRes = (*smartInterface)->SMARTReadData(smartInterface, &ataData);
        if (readRes == kIOReturnSuccess) {
            memset(outReading, 0, sizeof(*outReading));
            outReading->protocol = MDExternalSmartProtocolATA;
            outReading->ataThresholdExceeded = (statusRes == kIOReturnSuccess && exceeded) ? YES : NO;
            outReading->rawDataLength = (uint32_t)sizeof(ataData);
            memcpy(outReading->rawData, &ataData, sizeof(ataData));
            success = YES;
        }
        (*smartInterface)->Release(smartInterface);
    }

    IODestroyPlugInInterface(plugInInterface);
    return success;
}

BOOL MDReadExternalSmartForBSDName(NSString *bsdName, MDExternalSmartRawReading *outReading) {
    if (bsdName.length == 0 || outReading == NULL) {
        return NO;
    }

    CFMutableDictionaryRef matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsdName.UTF8String);
    if (!matching) {
        return NO;
    }

    io_service_t current = IOServiceGetMatchingService(kIOMainPortDefault, matching);
    if (current == IO_OBJECT_NULL) {
        return NO;
    }

    BOOL sawDisallowed = NO;
    BOOL sawAllowedExternal = NO;
    io_service_t nvmeSmartNode = IO_OBJECT_NULL;
    io_service_t ataSmartNode = IO_OBJECT_NULL;

    for (int depth = 0; depth < 32 && current != IO_OBJECT_NULL; depth++) {
        if (MDIsAllowedExternalInterconnect(current, &sawDisallowed)) {
            sawAllowedExternal = YES;
        }
        if (sawDisallowed) {
            IOObjectRelease(current);
            break;
        }

        if (nvmeSmartNode == IO_OBJECT_NULL &&
            MDEntryHasBooleanProperty(current, CFSTR(kIOPropertyNVMeSMARTCapableKey))) {
            IOObjectRetain(current);
            nvmeSmartNode = current;
        }
        if (ataSmartNode == IO_OBJECT_NULL &&
            MDEntryHasBooleanProperty(current, CFSTR(kIOPropertySMARTCapableKey))) {
            IOObjectRetain(current);
            ataSmartNode = current;
        }

        io_registry_entry_t parent = IO_OBJECT_NULL;
        kern_return_t kr = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent);
        IOObjectRelease(current);
        if (kr != KERN_SUCCESS || parent == IO_OBJECT_NULL) {
            break;
        }
        current = parent;
    }

    BOOL success = NO;
    if (!sawDisallowed && sawAllowedExternal) {
        if (nvmeSmartNode != IO_OBJECT_NULL) {
            success = MDReadNVMeSmartFromService(nvmeSmartNode, outReading);
        }
        if (!success && ataSmartNode != IO_OBJECT_NULL) {
            success = MDReadATASmartFromService(ataSmartNode, outReading);
        }
    }

    if (nvmeSmartNode != IO_OBJECT_NULL) {
        IOObjectRelease(nvmeSmartNode);
    }
    if (ataSmartNode != IO_OBJECT_NULL) {
        IOObjectRelease(ataSmartNode);
    }

    return success;
}

BOOL MDReadInternalSmartForBSDName(NSString *bsdName, MDExternalSmartRawReading *outReading) {
    if (bsdName.length == 0 || outReading == NULL) {
        return NO;
    }

    CFMutableDictionaryRef matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsdName.UTF8String);
    if (!matching) {
        return NO;
    }

    io_service_t current = IOServiceGetMatchingService(kIOMainPortDefault, matching);
    if (current == IO_OBJECT_NULL) {
        return NO;
    }

    BOOL sawExternal = NO;
    io_service_t nvmeSmartNode = IO_OBJECT_NULL;
    io_service_t ataSmartNode = IO_OBJECT_NULL;

    for (int depth = 0; depth < 32 && current != IO_OBJECT_NULL; depth++) {
        CFTypeRef protoRef = IORegistryEntryCreateCFProperty(
            current,
            CFSTR(kIOPropertyProtocolCharacteristicsKey),
            kCFAllocatorDefault,
            0
        );
        if (protoRef) {
            if (CFGetTypeID(protoRef) == CFDictionaryGetTypeID()) {
                NSDictionary *proto = (__bridge NSDictionary *)protoRef;
                NSString *location = proto[@kIOPropertyPhysicalInterconnectLocationKey];
                if ([location isKindOfClass:[NSString class]] &&
                    [location isEqualToString:@kIOPropertyExternalKey]) {
                    sawExternal = YES;
                }
            }
            CFRelease(protoRef);
        }
        if (sawExternal) {
            IOObjectRelease(current);
            break;
        }

        if (nvmeSmartNode == IO_OBJECT_NULL &&
            MDEntryHasBooleanProperty(current, CFSTR(kIOPropertyNVMeSMARTCapableKey))) {
            IOObjectRetain(current);
            nvmeSmartNode = current;
        }
        if (ataSmartNode == IO_OBJECT_NULL &&
            MDEntryHasBooleanProperty(current, CFSTR(kIOPropertySMARTCapableKey))) {
            IOObjectRetain(current);
            ataSmartNode = current;
        }

        io_registry_entry_t parent = IO_OBJECT_NULL;
        kern_return_t kr = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent);
        IOObjectRelease(current);
        if (kr != KERN_SUCCESS || parent == IO_OBJECT_NULL) {
            break;
        }
        current = parent;
    }

    BOOL success = NO;
    if (!sawExternal) {
        if (nvmeSmartNode != IO_OBJECT_NULL) {
            success = MDReadNVMeSmartFromService(nvmeSmartNode, outReading);
        }
        if (!success && ataSmartNode != IO_OBJECT_NULL) {
            success = MDReadATASmartFromService(ataSmartNode, outReading);
        }
    }

    if (nvmeSmartNode != IO_OBJECT_NULL) {
        IOObjectRelease(nvmeSmartNode);
    }
    if (ataSmartNode != IO_OBJECT_NULL) {
        IOObjectRelease(ataSmartNode);
    }

    return success;
}
