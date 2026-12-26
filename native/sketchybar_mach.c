#include <bootstrap.h>
#include <mach/mach.h>
#include <stdint.h>
#include <string.h>

struct bar_message {
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_ool_descriptor_t data;
};

static mach_port_t lookup(char *name) {
    mach_port_t bootstrap = MACH_PORT_NULL;
    if (task_get_special_port(mach_task_self(), TASK_BOOTSTRAP_PORT, &bootstrap) != KERN_SUCCESS ||
        !MACH_PORT_VALID(bootstrap)) return MACH_PORT_NULL;
    mach_port_t port = MACH_PORT_NULL;
    kern_return_t result = bootstrap_look_up(bootstrap, name, &port);
    mach_port_deallocate(mach_task_self(), bootstrap);
    return result == KERN_SUCCESS ? port : MACH_PORT_NULL;
}

uint8_t okiro_bar_send(const uint8_t *bar, size_t length, const uint8_t *bytes, size_t size) {
    if (!bytes || size < 3 || size > 65536 || !bytes[0] ||
        bytes[size - 1] || bytes[size - 2]) return 0;
    for (size_t i = 1; i < size - 1; ++i)
        if (!bytes[i] && !bytes[i - 1]) return 0;

    char name[BOOTSTRAP_MAX_NAME_LEN] = "git.felix.";
    const size_t prefix = sizeof("git.felix.") - 1;
    if (!bar || !length || length >= sizeof(name) - prefix || memchr(bar, 0, length)) return 0;
    memcpy(name + prefix, bar, length);
    name[prefix + length] = 0;

    for (int attempt = 0; attempt < 2; ++attempt) {
        mach_port_t port = lookup(name);
        if (!MACH_PORT_VALID(port)) return 0;
        struct bar_message msg = {0};
        msg.header.msgh_remote_port = port;
        msg.header.msgh_bits = MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0) | MACH_MSGH_BITS_COMPLEX;
        msg.header.msgh_size = sizeof(msg);
        msg.body.msgh_descriptor_count = 1;
        msg.data.address = (void *)bytes;
        msg.data.size = (mach_msg_size_t)size;
        msg.data.copy = MACH_MSG_VIRTUAL_COPY;
        msg.data.type = MACH_MSG_OOL_DESCRIPTOR;
        mach_msg_return_t result = mach_msg(&msg.header, MACH_SEND_MSG | MACH_SEND_TIMEOUT,
                                            sizeof(msg), 0, MACH_PORT_NULL, 10, MACH_PORT_NULL);
        // Only timeout returns a new OOL mapping and send right. Other errors can still point into the caller's buffer.
        if (result == MACH_SEND_TIMED_OUT) mach_msg_destroy(&msg.header);
        mach_port_deallocate(mach_task_self(), port);
        if (result == MACH_MSG_SUCCESS) return 1;
        if (result != MACH_SEND_INVALID_DEST) break;
    }
    return 0;
}
