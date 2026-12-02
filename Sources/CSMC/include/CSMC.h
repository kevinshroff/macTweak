#ifndef CSMC_H
#define CSMC_H

#include <stdint.h>
#include <IOKit/IOKitLib.h>

/// Metadata the SMC reports for a key.
typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyInfo;

/// Opens a user client connection to the AppleSMC service.
kern_return_t SMCOpen(io_connect_t *outConnection);

/// Closes a connection returned by SMCOpen.
kern_return_t SMCClose(io_connect_t connection);

/// Reads a key's size, type and attributes. `outResult` receives the SMC firmware result (0 = OK).
kern_return_t SMCGetKeyInfo(io_connect_t connection, uint32_t key, SMCKeyInfo *outInfo, uint8_t *outResult);

/// Reads up to 32 bytes of a key's value into `outBytes` (which must hold 32 bytes).
kern_return_t SMCReadKey(io_connect_t connection, uint32_t key, SMCKeyInfo info, uint8_t *outBytes, uint8_t *outResult);

/// Writes `info.dataSize` bytes to a key. Requires root on Apple Silicon.
kern_return_t SMCWriteKey(io_connect_t connection, uint32_t key, SMCKeyInfo info, const uint8_t *bytes, uint8_t *outResult);

/// Returns the key stored at `index` (0 ..< value of "#KEY").
kern_return_t SMCGetKeyAtIndex(io_connect_t connection, uint32_t index, uint32_t *outKey, uint8_t *outResult);

#endif
