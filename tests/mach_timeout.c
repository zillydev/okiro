#include <bootstrap.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static mach_port_t receiver;
static unsigned destroyed;
static const uint8_t payload[] = "arg\0";

static kern_return_t private_lookup(mach_port_t bootstrap, char *name, mach_port_t *port) {
    (void)bootstrap;
    if (strcmp(name, "git.felix.okiro-test-nonexistent")) return KERN_FAILURE;
    *port = receiver;
    return mach_port_mod_refs(mach_task_self(), receiver, MACH_PORT_RIGHT_SEND, 1);
}

static void check_destroy(mach_msg_header_t *header);

// Only name resolution is faked. The kernel sends to a full queue owned by this process.
#define bootstrap_look_up private_lookup
#define mach_msg_destroy check_destroy
#include "../native/sketchybar_mach.c"
#undef mach_msg_destroy
#undef bootstrap_look_up

static void check_destroy(mach_msg_header_t *header) {
    struct bar_message *msg = (struct bar_message *)header;
    mach_vm_address_t address = (mach_vm_address_t)msg->data.address;
    if (msg->data.address == payload) return;
    mach_msg_destroy(header);
    uint8_t byte;
    mach_vm_size_t n;
    if (mach_vm_read_overwrite(mach_task_self(), address, 1, (mach_vm_address_t)&byte, &n) ==
        KERN_INVALID_ADDRESS) ++destroyed;
}

int main(void) {
    mach_port_t task = mach_task_self();
    if (mach_port_allocate(task, MACH_PORT_RIGHT_RECEIVE, &receiver) ||
        mach_port_insert_right(task, receiver, receiver, MACH_MSG_TYPE_MAKE_SEND)) return 1;
    mach_port_limits_t limits = {.mpl_qlimit = 1};
    if (mach_port_set_attributes(task, receiver, MACH_PORT_LIMITS_INFO,
                                 (mach_port_info_t)&limits, MACH_PORT_LIMITS_INFO_COUNT)) return 2;
    mach_msg_header_t fill = {.msgh_remote_port = receiver, .msgh_size = sizeof(fill),
                              .msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0)};
    if (mach_msg(&fill, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(fill), 0, 0, 10, 0)) return 3;
    const uint8_t bar[] = "okiro-test-nonexistent";
    for (int i = 0; i < 8; ++i) {
        if (okiro_bar_send(bar, sizeof(bar) - 1, payload, sizeof(payload))) return 4;
    }
    mach_port_urefs_t refs;
    if (mach_port_get_refs(task, receiver, MACH_PORT_RIGHT_SEND, &refs)) return 5;
    if (mach_port_deallocate(task, receiver) ||
        mach_port_mod_refs(task, receiver, MACH_PORT_RIGHT_RECEIVE, -1)) return 6;
    printf("Mach timeout cleanup released %u/8 mappings. Send references remaining = %u (expected 1)\n", destroyed, refs);
    return destroyed == 8 && refs == 1 ? 0 : 7;
}
