#pragma once

#include <JavaScriptExecutionCxx/Runtime.hpp>
#include <NitroUICore/HybridAnimationFrameSchedulerSpec.hpp>

namespace margelo::nitro::core {

/// `requestAnimationFrame` over the frames of the runtime whose script
/// created the object. A callback takes its frame's time in milliseconds
/// since the runtime started, the origin `performance.now()` counts from.
class HybridAnimationFrameScheduler final : public HybridAnimationFrameSchedulerSpec {
public:
  HybridAnimationFrameScheduler();

  double requestAnimationFrame(const Callback<void(double)>& callback) override;
  void cancelAnimationFrame(double id) override;

private:
  bitmeadow::javascript::WeakRuntime runtime;
};

} // namespace margelo::nitro::core
