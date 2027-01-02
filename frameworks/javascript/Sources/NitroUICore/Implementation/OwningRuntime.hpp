#pragma once

#include <JavaScriptExecutionCxx/Runtime.hpp>
#include <cmath>
#include <stdexcept>
#include <string>

namespace margelo::nitro::core {

/// The runtime whose script is creating an object named `type`. Throws where
/// no script is: native code cannot create an object that belongs to a
/// runtime's loop.
inline bitmeadow::javascript::WeakRuntime creatingRuntime(const char* type) {
  if (auto runtime = bitmeadow::javascript::Runtime::current())
    return bitmeadow::javascript::WeakRuntime(*runtime);
  throw std::runtime_error(std::string(type) + " belongs to the runtime whose script creates it, and no script is running.");
}

/// Whether a number a script passed can name a timer or a frame request.
inline bool isName(double id) {
  return std::isfinite(id) && id >= 1 && id <= 0x1p53 && std::floor(id) == id;
}

/// Milliseconds from the runtime's start to `time` on its driver's clock.
inline double millisecondsSinceStart(const bitmeadow::javascript::Runtime& runtime, bitmeadow::javascript::UInt64 time) {
  const auto origin = runtime.origin();
  return time > origin ? static_cast<double>(time - origin) / 1'000'000.0 : 0;
}

} // namespace margelo::nitro::core
