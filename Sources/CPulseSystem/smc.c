// SMC access through the AppleSMC IOKit user client.
// Reads work for every user. pulse_smc_write works only as root: only the
// fan helper daemon calls it, never the app.

#include "CPulseSystem.h"

#include <IOKit/IOKitLib.h>
#include <stdlib.h>
#include <string.h>

enum {
    kSMCUserClientSelector = 2,   // kSMCHandleYPCEvent
    kSMCCmdReadBytes       = 5,
    kSMCCmdWriteBytes      = 6,
    kSMCCmdReadIndex       = 8,
    kSMCCmdReadKeyInfo     = 9,
};

typedef struct {
    uint8_t  major;
    uint8_t  minor;
    uint8_t  build;
    uint8_t  reserved;
    uint16_t release;
} SMCVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCPLimitData;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t  dataAttributes;
} SMCKeyInfoData;

typedef struct {
    uint32_t       key;
    SMCVersion     vers;
    SMCPLimitData  pLimitData;
    SMCKeyInfoData keyInfo;
    uint8_t        result;
    uint8_t        status;
    uint8_t        data8;
    uint32_t       data32;
    uint8_t        bytes[32];
} SMCParamStruct;

_Static_assert(sizeof(SMCParamStruct) == 80, "SMCParamStruct must match the kernel layout");

struct PulseSMC {
    io_connect_t connection;
    // Small key-info cache: the SMC is slow and key info never changes.
    uint32_t cacheKeys[256];
    SMCKeyInfoData cacheInfo[256];
    int cacheCount;
};

PulseSMC *pulse_smc_open(void) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (service == IO_OBJECT_NULL) {
        return NULL;
    }
    io_connect_t connection = IO_OBJECT_NULL;
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, &connection);
    IOObjectRelease(service);
    if (kr != KERN_SUCCESS) {
        return NULL;
    }
    PulseSMC *smc = calloc(1, sizeof(PulseSMC));
    if (smc == NULL) {
        IOServiceClose(connection);
        return NULL;
    }
    smc->connection = connection;
    return smc;
}

void pulse_smc_close(PulseSMC *smc) {
    if (smc == NULL) {
        return;
    }
    IOServiceClose(smc->connection);
    free(smc);
}

static bool smc_call(PulseSMC *smc, SMCParamStruct *input, SMCParamStruct *output) {
    size_t outSize = sizeof(SMCParamStruct);
    kern_return_t kr = IOConnectCallStructMethod(smc->connection, kSMCUserClientSelector,
                                                 input, sizeof(SMCParamStruct),
                                                 output, &outSize);
    return kr == KERN_SUCCESS && output->result == 0;
}

static bool smc_key_info_raw(PulseSMC *smc, uint32_t key, SMCKeyInfoData *outInfo) {
    for (int i = 0; i < smc->cacheCount; i++) {
        if (smc->cacheKeys[i] == key) {
            *outInfo = smc->cacheInfo[i];
            return true;
        }
    }
    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    input.key = key;
    input.data8 = kSMCCmdReadKeyInfo;
    if (!smc_call(smc, &input, &output)) {
        return false;
    }
    *outInfo = output.keyInfo;
    if (smc->cacheCount < 256) {
        smc->cacheKeys[smc->cacheCount] = key;
        smc->cacheInfo[smc->cacheCount] = output.keyInfo;
        smc->cacheCount++;
    }
    return true;
}

bool pulse_smc_key_info(PulseSMC *smc, uint32_t key, PulseSMCKeyInfo *outInfo) {
    SMCKeyInfoData info;
    if (!smc_key_info_raw(smc, key, &info)) {
        return false;
    }
    outInfo->dataSize = info.dataSize;
    outInfo->dataType = info.dataType;
    outInfo->attributes = info.dataAttributes;
    return true;
}

bool pulse_smc_read(PulseSMC *smc, uint32_t key, uint8_t *outBytes, uint32_t *outSize, uint32_t *outType) {
    SMCKeyInfoData info;
    if (!smc_key_info_raw(smc, key, &info)) {
        return false;
    }
    if (info.dataSize == 0 || info.dataSize > 32) {
        return false;
    }
    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    input.key = key;
    input.keyInfo.dataSize = info.dataSize;
    input.data8 = kSMCCmdReadBytes;
    if (!smc_call(smc, &input, &output)) {
        return false;
    }
    memcpy(outBytes, output.bytes, info.dataSize);
    *outSize = info.dataSize;
    *outType = info.dataType;
    return true;
}

uint32_t pulse_smc_key_at_index(PulseSMC *smc, uint32_t index) {
    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    input.data8 = kSMCCmdReadIndex;
    input.data32 = index;
    if (!smc_call(smc, &input, &output)) {
        return 0;
    }
    return output.key;
}

bool pulse_smc_write(PulseSMC *smc, uint32_t key, const uint8_t *bytes, uint32_t size) {
    PulseSMCKeyInfo info;
    if (!pulse_smc_key_info(smc, key, &info) || info.dataSize != size || size > 32) {
        return false;
    }
    SMCParamStruct input;
    SMCParamStruct output;
    memset(&input, 0, sizeof(input));
    memset(&output, 0, sizeof(output));
    input.key = key;
    input.keyInfo.dataSize = size;
    input.data8 = kSMCCmdWriteBytes;
    memcpy(input.bytes, bytes, size);
    return smc_call(smc, &input, &output);
}
