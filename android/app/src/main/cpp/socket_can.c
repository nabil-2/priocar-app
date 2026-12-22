/* Listen only on a preconfigured CAN interface. There is no transmit API.
 * The three SIOCG* requests read the index, hardware type and current flags. */
#include <jni.h>
#include <errno.h>
#include <linux/can.h>
#include <linux/can/raw.h>
#include <linux/if.h>
#include <linux/if_arp.h>
#include <linux/sockios.h>
#include <poll.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>

#define FAILED (-1)
#define NO_FRAME (-2)

JNIEXPORT jint JNICALL Java_de_nabil_priocar_SocketCan_openSocket(
        JNIEnv *env, jobject self, jstring name, jintArray allowed) {
    (void) self;
    if (!name || !allowed) return FAILED;
    const jsize count = (*env)->GetArrayLength(env, allowed);
    if (count < 1 || count > CAN_RAW_FILTER_MAX) return FAILED;

    const char *device = (*env)->GetStringUTFChars(env, name, NULL);
    if (!device) return FAILED;
    struct ifreq info = {0};
    if (!strcmp(device, "can0") || !strcmp(device, "can1")) {
        memcpy(info.ifr_name, device, sizeof("can0"));
    }
    (*env)->ReleaseStringUTFChars(env, name, device);
    if (!info.ifr_name[0]) return FAILED;

    jint ids[CAN_RAW_FILTER_MAX];
    struct can_filter filters[CAN_RAW_FILTER_MAX];
    (*env)->GetIntArrayRegion(env, allowed, 0, count, ids);
    if ((*env)->ExceptionCheck(env)) return FAILED;
    for (jsize n = 0; n < count; ++n) {
        if ((unsigned) ids[n] > CAN_SFF_MASK) return FAILED;
        filters[n].can_id = (canid_t) ids[n];
        filters[n].can_mask = CAN_EFF_FLAG | CAN_RTR_FLAG | CAN_SFF_MASK;
    }

    const int fd = socket(AF_CAN, SOCK_RAW | SOCK_CLOEXEC | SOCK_NONBLOCK, CAN_RAW);
    if (fd < 0) return FAILED;
    struct sockaddr_can address = {0};
    address.can_family = AF_CAN;
    if (ioctl(fd, SIOCGIFINDEX, &info) < 0 || info.ifr_ifindex <= 0) goto fail;
    address.can_ifindex = info.ifr_ifindex; /* Never bind the all-interfaces wildcard. */
    if (ioctl(fd, SIOCGIFHWADDR, &info) < 0 || info.ifr_hwaddr.sa_family != ARPHRD_CAN) goto fail;
    if (ioctl(fd, SIOCGIFFLAGS, &info) < 0 ||
            !(info.ifr_flags & IFF_UP) || (info.ifr_flags & IFF_LOOPBACK)) goto fail;

    /* Install the exact standard data-ID allowlist before any reception. */
    if (setsockopt(fd, SOL_CAN_RAW, CAN_RAW_FILTER, filters, count * sizeof(*filters)) < 0) goto fail;
    if (bind(fd, (const struct sockaddr *) &address, sizeof(address)) < 0) goto fail;
    return fd;
fail:
    close(fd);
    return FAILED;
}

JNIEXPORT jint JNICALL Java_de_nabil_priocar_SocketCan_nextFrame(
        JNIEnv *env, jobject self, jint fd, jbyteArray payload) {
    (void) self;
    if (fd < 0 || !payload || (*env)->GetArrayLength(env, payload) != CAN_MAX_DLEN) return FAILED;
    struct pollfd watch = {.fd = fd, .events = POLLIN};
    const int ready = poll(&watch, 1, 200);
    if (ready == 0 || (ready < 0 && errno == EINTR)) return NO_FRAME;
    if (ready < 0 || (watch.revents & (POLLERR | POLLHUP | POLLNVAL))) return FAILED;
    if (!(watch.revents & POLLIN)) return NO_FRAME;

    struct can_frame frame = {0};
    struct iovec part = {.iov_base = &frame, .iov_len = sizeof(frame)};
    struct msghdr msg = {.msg_iov = &part, .msg_iovlen = 1};
    const ssize_t size = recvmsg(fd, &msg, MSG_DONTWAIT);
    if (size < 0) return errno == EINTR || errno == EAGAIN ? NO_FRAME : FAILED;
    /* MSG_DONTROUTE on SocketCAN denotes local loopback from another socket.
     * Accept only complete, externally received classical CAN data frames. */
    if ((msg.msg_flags & (MSG_DONTROUTE | MSG_TRUNC)) || size != CAN_MTU ||
            (frame.can_id & ~CAN_SFF_MASK) || frame.can_dlc > CAN_MAX_DLEN) return NO_FRAME;
    (*env)->SetByteArrayRegion(env, payload, 0, frame.can_dlc, (const jbyte *) frame.data);
    return (jint) ((frame.can_id << 4) | frame.can_dlc);
}

JNIEXPORT void JNICALL Java_de_nabil_priocar_SocketCan_closeSocket(
        JNIEnv *env, jobject self, jint fd) {
    (void) env;
    (void) self;
    if (fd >= 0) close(fd);
}
