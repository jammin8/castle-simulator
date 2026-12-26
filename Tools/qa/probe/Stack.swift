import Darwin

private func strip(_ p: UInt64) -> UInt { UInt(p & 0x0000_007f_ffff_ffff) }

func stackOf(_ thread: thread_t, _ out: UnsafeMutablePointer<UInt>, _ limit: Int) -> Int {
  var state = arm_thread_state64_t()
  var count = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<UInt32>.size)
  let words = Int(count)
  var n = 0
  withUnsafeMutablePointer(to: &state) { p in
    p.withMemoryRebound(to: natural_t.self, capacity: words) { raw in
      guard thread_suspend(thread) == KERN_SUCCESS else { return }
      if thread_get_state(thread, 6, raw, &count) == KERN_SUCCESS {
        out[0] = strip(p.pointee.__pc)
        out[1] = strip(p.pointee.__lr)
        n = 2
        var frame = strip(p.pointee.__fp)
        var pair: (UInt64, UInt64) = (0, 0)
        while n < limit, frame > 0x1000, frame & 7 == 0 {
          var got: vm_size_t = 0
          let ok = withUnsafeMutablePointer(to: &pair) { vm_read_overwrite(mach_task_self_, vm_address_t(frame), 16, vm_address_t(UInt(bitPattern: $0)), &got) }
          guard ok == KERN_SUCCESS, got == 16 else { break }
          let next = strip(pair.0), back = strip(pair.1)
          if back == 0 { break }
          out[n] = back
          n += 1
          if next <= frame { break }
          frame = next
        }
      }
      thread_resume(thread)
    }
  }
  return n
}

private func footprint() -> task_vm_info_data_t {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
  _ = withUnsafeMutablePointer(to: &info) { p in
    p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
  }
  return info
}

func footprintBytes() -> UInt64 { UInt64(footprint().phys_footprint) }
func footprintPeak() -> UInt64 { UInt64(footprint().ledger_phys_footprint_peak) }
