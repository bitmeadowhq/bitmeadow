#include <NitroUICore/HybridAnimationFrameScheduler.hpp>

#include "OwningRuntime.hpp"

namespace margelo::nitro::core {

using bitmeadow::javascript::UInt64;

HybridAnimationFrameScheduler::HybridAnimationFrameScheduler() : runtime(creatingRuntime("AnimationFrameScheduler")) {}

double HybridAnimationFrameScheduler::requestAnimationFrame(const Callback<void(double)>& callback) {
  auto held = runtime.lock();
  if (!held)
    return 0;
  // The loop reports what the callback throws. It holds the callback, so the
  // callback names the runtime weakly.
  return static_cast<double>(held->requestFrame([callback, runtime = runtime](UInt64 time) {
    if (auto held = runtime.lock())
      callback.callSync(millisecondsSinceStart(*held, time));
  }));
}

void HybridAnimationFrameScheduler::cancelAnimationFrame(double id) {
  if (auto held = runtime.lock(); held && isName(id))
    held->cancelFrame(static_cast<UInt64>(id));
}

} // namespace margelo::nitro::core
