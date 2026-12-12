
#ifndef NN_ACCELERATOR_PROFILING_H_
#define NN_ACCELERATOR_PROFILING_H_

#include <stddef.h>
#include <stdint.h>

namespace nn_profile {

constexpr uint64_t kMagic = 0x5052464C4F473031ULL;  // "PRFLOG01"
constexpr uint32_t kCapacity = 2048;

enum EventType : uint8_t {
  kBegin = 1,
  kEnd = 2,
};

struct Event {
  uint64_t data;
};

struct Mailbox {
  uint64_t magic;
  volatile uint64_t event_count;
  uint64_t capacity;
  Event events[kCapacity];
};

static_assert(sizeof(Event) == 8, "Profile event must be 8 bytes");
static_assert(offsetof(Mailbox, events) == 24,
              "Unexpected profiling mailbox layout");

inline uint64_t EncodeEvent(EventType type,
                            uint32_t subgraph_id,
                            uint32_t operator_id,
                            int32_t builtin_code) {
  return (static_cast<uint64_t>(
              static_cast<uint32_t>(builtin_code)) << 32) |
         ((static_cast<uint64_t>(operator_id) & 0xFFFF) << 16) |
         ((static_cast<uint64_t>(subgraph_id) & 0xFF) << 8) |
         static_cast<uint64_t>(type);
}

inline void EmitEvent(volatile Mailbox* mailbox,
                      EventType type,
                      uint32_t subgraph_id,
                      uint32_t operator_id,
                      int32_t builtin_code) {
  const uint64_t index = mailbox->event_count;

  if (index >= kCapacity) {
    return;
  }

  mailbox->events[index].data =
      EncodeEvent(type, subgraph_id, operator_id, builtin_code);

  // Ensure the event record is visible before publishing the new count.
  asm volatile("fence rw, rw" ::: "memory");
  mailbox->event_count = index + 1;
}

}  // namespace nn_profile

#endif  // NN_ACCELERATOR_PROFILING_H_


