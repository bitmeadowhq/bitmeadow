#pragma once

#include <JavaScriptExecutionCxx/Runtime.hpp>
#include <NitroUICore/HybridTimersSpec.hpp>

namespace margelo::nitro::core {

/// `setTimeout` and `setInterval` over the timers of the runtime whose
/// script created the object. A timer belongs to that runtime: it outlives
/// this object, and the runtime drops it when it closes.
class HybridTimers final : public HybridTimersSpec {
public:
  HybridTimers();

  double setTimeout(const Callback<void()>& callback, double ms) override;
  void clearTimeout(double id) override;
  double setInterval(const Callback<void()>& callback, double ms) override;
  void clearInterval(double id) override;

private:
  double set(const Callback<void()>& callback, double ms, bool repeats);

  bitmeadow::javascript::WeakRuntime runtime;
};

} // namespace margelo::nitro::core
