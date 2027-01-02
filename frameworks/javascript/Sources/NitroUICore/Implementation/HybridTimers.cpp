#include <NitroUICore/HybridTimers.hpp>

#include "OwningRuntime.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>

namespace margelo::nitro::core {

using bitmeadow::javascript::UInt64;

namespace {

  constexpr UInt64 nanosecondsPerMillisecond = 1'000'000;

  // A delay that is not a positive number of at most 32 bits is zero, as
  // the spec states. An interval is at least a millisecond.
  UInt64 delay(double ms, bool repeats) {
    const double whole = std::isfinite(ms) && ms > 0 && ms <= INT32_MAX ? std::floor(ms) : 0;
    const auto milliseconds = static_cast<UInt64>(whole);
    return std::max<UInt64>(milliseconds, repeats ? 1 : 0) * nanosecondsPerMillisecond;
  }

} // namespace

HybridTimers::HybridTimers() : runtime(creatingRuntime("Timers")) {}

double HybridTimers::set(const Callback<void()>& callback, double ms, bool repeats) {
  auto held = runtime.lock();
  if (!held)
    return 0;
  // The loop reports what the callback throws.
  return static_cast<double>(held->setTimer(delay(ms, repeats), repeats, [callback] { callback.callSync(); }));
}

double HybridTimers::setTimeout(const Callback<void()>& callback, double ms) {
  return set(callback, ms, false);
}

double HybridTimers::setInterval(const Callback<void()>& callback, double ms) {
  return set(callback, ms, true);
}

void HybridTimers::clearTimeout(double id) {
  if (auto held = runtime.lock(); held && isName(id))
    held->clearTimer(static_cast<UInt64>(id));
}

void HybridTimers::clearInterval(double id) {
  clearTimeout(id);
}

} // namespace margelo::nitro::core
