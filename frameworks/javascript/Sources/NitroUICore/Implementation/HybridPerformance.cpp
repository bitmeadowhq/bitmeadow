#include <NitroUICore/HybridPerformance.hpp>

#include "OwningRuntime.hpp"

#include <chrono>

namespace margelo::nitro::core {

namespace {

  // The wall clock now, less the time the runtime has run.
  double startSinceEpoch(const bitmeadow::javascript::WeakRuntime& runtime) {
    const auto wall = std::chrono::duration<double, std::milli>(std::chrono::system_clock::now().time_since_epoch()).count();
    auto held = runtime.lock();
    return held ? wall - millisecondsSinceStart(*held, held->now()) : wall;
  }

} // namespace

HybridPerformance::HybridPerformance() : runtime(creatingRuntime("Performance")), timeOrigin(startSinceEpoch(runtime)) {}

double HybridPerformance::getTimeOrigin() {
  return timeOrigin;
}

double HybridPerformance::now() {
  auto held = runtime.lock();
  return held ? millisecondsSinceStart(*held, held->now()) : 0;
}

} // namespace margelo::nitro::core
