#ifndef CPULSESYSTEM_H
#define CPULSESYSTEM_H

#include <stdint.h>
#include <stdbool.h>
#include <CoreFoundation/CoreFoundation.h>

#ifdef __cplusplus
extern "C" {
#endif

// MARK: - SMC (System Management Controller)

/// Opaque connection to the AppleSMC user client.
typedef struct PulseSMC PulseSMC;

/// Information about one SMC key.
typedef struct {
    uint32_t dataSize;
    uint32_t dataType;   // four-character code, big-endian packed (e.g. 'sp78')
    uint8_t  attributes;
} PulseSMCKeyInfo;

/// Opens a connection to AppleSMC. Returns NULL if the service is unavailable.
PulseSMC *_Nullable pulse_smc_open(void);

/// Closes a connection opened by pulse_smc_open.
void pulse_smc_close(PulseSMC *_Nullable smc);

/// Reads the metadata of a key. Returns true on success.
bool pulse_smc_key_info(PulseSMC *_Nonnull smc, uint32_t key, PulseSMCKeyInfo *_Nonnull outInfo);

/// Reads the raw bytes of a key (up to 32). `outSize` receives the byte count.
/// Returns true on success.
bool pulse_smc_read(PulseSMC *_Nonnull smc, uint32_t key,
                    uint8_t *_Nonnull outBytes, uint32_t *_Nonnull outSize,
                    uint32_t *_Nonnull outType);

/// Writes the raw bytes of a key; `size` must match the key's size.
/// Needs root. Returns true on success.
bool pulse_smc_write(PulseSMC *_Nonnull smc, uint32_t key,
                     const uint8_t *_Nonnull bytes, uint32_t size);

/// Returns the key at a given enumeration index (0 ..< #KEY). Returns 0 on failure.
uint32_t pulse_smc_key_at_index(PulseSMC *_Nonnull smc, uint32_t index);

// MARK: - IOHID temperature sensors (Apple silicon)

/// Copies the current temperature sensors exposed through the IOHID event
/// system. Returns an array of dictionaries with keys "name" (CFString) and
/// "value" (CFNumber, degrees Celsius), or NULL if unavailable.
/// The caller owns the returned array.
CFArrayRef _Nullable pulse_hid_copy_temperatures(void);

/// Same as `pulse_hid_copy_temperatures`, for voltage (V) and current (A)
/// sensors of the power management unit.
CFArrayRef _Nullable pulse_hid_copy_power_sensors(void);

#ifdef __cplusplus
}
#endif

#endif /* CPULSESYSTEM_H */
