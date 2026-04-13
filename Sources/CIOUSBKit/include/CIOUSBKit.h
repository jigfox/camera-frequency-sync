#ifndef CIOUSBKIT_H
#define CIOUSBKIT_H

#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <CoreFoundation/CoreFoundation.h>

/// Helper functions to access IOKit USB UUID constants from Swift
CFUUIDRef CIOUSBKit_GetDeviceUserClientTypeID(void);
CFUUIDRef CIOUSBKit_GetCFPlugInInterfaceID(void);
CFUUIDRef CIOUSBKit_GetDeviceInterfaceID650(void);

#endif
