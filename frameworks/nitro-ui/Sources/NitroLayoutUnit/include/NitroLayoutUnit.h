#pragma once

#include <NitroLayout/Layout.h>

#ifdef __cplusplus
extern "C" {
#endif

struct SHUnit;

/// Creates NitroUI's layout unit, which defines `globalThis.nitroLayout`
/// over the functions of `Layout.h` once a runtime evaluates it.
struct SHUnit* sh_export_nitroLayout(void);

#ifdef __cplusplus
}
#endif
