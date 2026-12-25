// Exercise the real queue with a recording callback.
#define meta_sighandler_integer record_signal
#include "../kernel/Kernel.cpp"
#undef meta_sighandler_integer

static CL_INT received[SIG_STACK_SIZE], count_received;
ClaireBoolean* record_signal(CL_INT sig) {
  if (count_received < SIG_STACK_SIZE) received[count_received] = sig;
  ++count_received;
  return CTRUE;
}

static int check(const CL_INT* input, int length, const CL_INT* expected, int size) {
  count_received = 0;
  n_pending_signal = length;
  for (int i = 0; i < length; ++i) pending_signals[i] = input[i];
  kernel_pop_signal();
  if (n_pending_signal || count_received != size) return 1;
  for (int i = 0; i < size; ++i)
    if (received[i] != expected[i]) return 1;
  return 0;
}

// Exercise the actual enqueue path. The last slot is an overflow marker.
static int burst(int length) {
  count_received = 0;
  for (int i = 0; i < length; ++i)
    if (raise(i % 2 ? SIGTERM : SIGINT)) return 1;
  int size = length < SIG_STACK_SIZE ? length : SIG_STACK_SIZE;
  if (n_pending_signal != size) return 1;
  kernel_pop_signal();
  if (n_pending_signal || count_received != size) return 1;
  for (int i = 0; i < size; ++i) {
    int expected = i == SIG_STACK_SIZE - 1 ? -1 : (i % 2 ? SIGTERM : SIGINT);
    if (received[i] != expected) return 1;
  }
  return 0;
}

int main() {
  claire_runs = 1;
  const CL_INT mixed[] = {SIGINT, SIGTERM, SIGINT};
  const CL_INT pair[] = {SIGINT, SIGINT};
  const CL_INT repeated[] = {SIGTERM, SIGTERM};
  int failures = check(mixed, 3, mixed, 3);
  failures += check(pair, 2, pair, 1);
  failures += check(repeated, 2, repeated, 2);
  // Deliver signals synchronously to this test process only.
  if (signal(SIGINT, kernel_sighandler_integer) == SIG_ERR ||
      signal(SIGTERM, kernel_sighandler_integer) == SIG_ERR) return 4;
  count_received = 0;
  if (raise(SIGINT) || raise(SIGTERM) || raise(SIGINT)) return 4;
  kernel_pop_signal();
  if (count_received != 3 || received[0] != SIGINT ||
      received[1] != SIGTERM || received[2] != SIGINT) ++failures;
  failures += burst(SIG_STACK_SIZE - 1);
  failures += burst(SIG_STACK_SIZE);
  failures += burst(SIG_STACK_SIZE + 1);
  failures += burst(4 * SIG_STACK_SIZE);
  failures += burst(3); // Reuse after overflow.
  fprintf(stderr, "Signal queue: %d/9 failed\n", failures);
  return failures;
}
