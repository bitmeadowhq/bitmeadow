#pragma once

#include <NitroUICore/HybridPlatformSpec.hpp>
#include <NitroUICore/PlatformOS.hpp>

namespace margelo::nitro::core {

/// The platform a script runs on.
class HybridPlatform final : public HybridPlatformSpec {
public:
  static PlatformOS getOS() {
#if __APPLE__
    return PlatformOS::MACOS;
#else
    return PlatformOS::LINUX;
#endif
  }
};

} // namespace margelo::nitro::core
