#include "CSMC.h"
#include <string.h>

enum {
    kSMCUserClientIndex = 2,
    kSMCCmdReadBytes = 5,
    kSMCCmdWriteBytes = 6,
    kSMCCmdReadIndex = 8,
    kSMCCmdReadKeyInfo = 9,
};

typedef struct {
    uint8_t major;
    uint8_t minor;
    uint8_t build;
    uint8_t reserved;
    uint16_t release;
} SMCVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCPLimitData;

/// The parameter block exchanged with the AppleSMC user client.
typedef struct {
    uint32_t key;
    SMCVersion vers;
    SMCPLimitData pLimitData;
    SMCKeyInfo keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCParamStruct;

_Static_assert(sizeof(SMCParamStruct) == 80, "SMCParamStruct must match the kernel's 80-byte layout");

static kern_return_t SMCCall(io_connect_t connection, SMCParamStruct *input, SMCParamStruct *output) {
    size_t outputSize = sizeof(SMCParamStruct);
    return IOConnectCallStructMethod(connection, kSMCUserClientIndex,
                                     input, sizeof(SMCParamStruct),
                                     output, &outputSize);
}

kern_return_t SMCOpen(io_connect_t *outConnection) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (service == IO_OBJECT_NULL) {
        return kIOReturnNotFound;
    }
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, outConnection);
    IOObjectRelease(service);
    return kr;
}

kern_return_t SMCClose(io_connect_t connection) {
    return IOServiceClose(connection);
}

kern_return_t SMCGetKeyInfo(io_connect_t connection, uint32_t key, SMCKeyInfo *outInfo, uint8_t *outResult) {
    SMCParamStruct input, output;
    memset(&input, 0, sizeof input);
    memset(&output, 0, sizeof output);
    input.key = key;
    input.data8 = kSMCCmdReadKeyInfo;

    kern_return_t kr = SMCCall(connection, &input, &output);
    *outResult = output.result;
    if (kr == KERN_SUCCESS && output.result == 0) {
        *outInfo = output.keyInfo;
    }
    return kr;
}

kern_return_t SMCReadKey(io_connect_t connection, uint32_t key, SMCKeyInfo info, uint8_t *outBytes, uint8_t *outResult) {
    SMCParamStruct input, output;
    memset(&input, 0, sizeof input);
    memset(&output, 0, sizeof output);
    input.key = key;
    input.keyInfo.dataSize = info.dataSize;
    input.data8 = kSMCCmdReadBytes;

    kern_return_t kr = SMCCall(connection, &input, &output);
    *outResult = output.result;
    if (kr == KERN_SUCCESS && output.result == 0) {
        memcpy(outBytes, output.bytes, sizeof output.bytes);
    }
    return kr;
}

kern_return_t SMCWriteKey(io_connect_t connection, uint32_t key, SMCKeyInfo info, const uint8_t *bytes, uint8_t *outResult) {
    SMCParamStruct input, output;
    memset(&input, 0, sizeof input);
    memset(&output, 0, sizeof output);
    input.key = key;
    input.keyInfo.dataSize = info.dataSize;
    input.data8 = kSMCCmdWriteBytes;
    uint32_t count = info.dataSize > sizeof input.bytes ? (uint32_t)sizeof input.bytes : info.dataSize;
    memcpy(input.bytes, bytes, count);

    kern_return_t kr = SMCCall(connection, &input, &output);
    *outResult = output.result;
    return kr;
}

kern_return_t SMCGetKeyAtIndex(io_connect_t connection, uint32_t index, uint32_t *outKey, uint8_t *outResult) {
    SMCParamStruct input, output;
    memset(&input, 0, sizeof input);
    memset(&output, 0, sizeof output);
    input.data8 = kSMCCmdReadIndex;
    input.data32 = index;

    kern_return_t kr = SMCCall(connection, &input, &output);
    *outResult = output.result;
    if (kr == KERN_SUCCESS && output.result == 0) {
        *outKey = output.key;
    }
    return kr;
}
