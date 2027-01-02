#pragma once

#include <JavaScriptExecutionCxx/Runtime.hpp>
#include <NitroUICore/HybridPerformanceSpec.hpp>

namespace margelo::nitro::core {

/// `performance` for the runtime whose script created the object: time since
/// that runtime started, on its driver's clock.
class HybridPerformance final : public HybridPerformanceSpec {
public:
  HybridPerformance();

  /// When the runtime started, in milliseconds since the Unix epoch. Fixed
  /// when the object is created.
  double getTimeOrigin() override;
  /// Milliseconds since the runtime started.
  double now() override;

private:
  bitmeadow::javascript::WeakRuntime runtime;
  double timeOrigin;
};

} // namespace margelo::nitro::core
