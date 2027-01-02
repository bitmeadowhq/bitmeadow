#pragma once

#include <NitroUICore/HybridLoggerSpec.hpp>
#include <string>

namespace margelo::nitro::core {

/// What `console` writes to: the unified log on macOS, and standard error on
/// Linux, where the session's journal collects it.
class HybridLogger final : public HybridLoggerSpec {
public:
  static void debug(const std::string& message);
  static void info(const std::string& message);
  static void warn(const std::string& message);
  static void error(const std::string& message);
};

} // namespace margelo::nitro::core
