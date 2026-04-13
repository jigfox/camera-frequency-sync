#include "include/CIOUSBKit.h"

CFUUIDRef CIOUSBKit_GetDeviceUserClientTypeID(void) {
    return kIOUSBDeviceUserClientTypeID;
}

CFUUIDRef CIOUSBKit_GetCFPlugInInterfaceID(void) {
    return kIOCFPlugInInterfaceID;
}

CFUUIDRef CIOUSBKit_GetDeviceInterfaceID650(void) {
    return kIOUSBDeviceInterfaceID650;
}
