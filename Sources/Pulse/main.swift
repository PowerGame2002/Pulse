import PulseCore
import Foundation
let s = Sampler.sampleOnce()
for d in s.devices.sorted(by: { $0.category < $1.category }) {
  print("== \(d.name) [\(d.id)] \(d.detail ?? "")")
  for r in s.readings.filter({ $0.deviceID == d.id }).sorted(by: { ($0.kind, $0.order) < ($1.kind, $1.order) }) {
    print("   \(r.kind.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0)) \(r.name.padding(toLength: 30, withPad: " ", startingAt: 0)) \(String(format: "%.2f", r.value)) \(r.unit.rawValue) \(r.parentID ?? "")")
  }
}
