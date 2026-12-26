#ifndef ADBLOCK_BRIDGE_H
#define ADBLOCK_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Converts newline-delimited EasyList / uBlock / Brave filter rules into a
/// WebKit Content Blocker JSON string (compatible with WKContentRuleListStore).
///
/// The returned string is heap-allocated and MUST be freed with
/// `adblock_bridge_free_string`. Returns NULL only on invalid input pointers.
char *adblock_bridge_convert_rules(const char *rules_utf8);

/// Frees a string previously returned by `adblock_bridge_convert_rules`.
void adblock_bridge_free_string(char *ptr);

/// Returns a static version identifier for the embedded adblock-rust bridge.
const char *adblock_bridge_version(void);

#ifdef __cplusplus
}
#endif

#endif /* ADBLOCK_BRIDGE_H */
