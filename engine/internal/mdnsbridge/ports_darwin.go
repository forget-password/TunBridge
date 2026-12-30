//go:build darwin

package mdnsbridge

/*
#include <arpa/inet.h>
#include <libproc.h>
#include <netinet/in.h>
#include <stdlib.h>
#include <string.h>
#include <sys/proc_info.h>
#include <sys/socket.h>
#include <unistd.h>

// discover_mdns_unicast_ports finds IPv4 UDP ports bound to upstream_ip_nbo
// (in network byte order) owned by processes (excluding self) that also hold
// an open UDP socket on port 5353. Returns the number of ports written to out_ports.
static int discover_mdns_unicast_ports(uint32_t upstream_ip_nbo, uint16_t *out_ports, int max_ports) {
    if (!out_ports || max_ports <= 0 || upstream_ip_nbo == 0) {
        return 0;
    }

    int bytes = proc_listpids(PROC_ALL_PIDS, 0, NULL, 0);
    if (bytes <= 0) {
        return 0;
    }
    int cap_bytes = bytes * 2;
    pid_t *pids = (pid_t *)malloc((size_t)cap_bytes);
    if (!pids) {
        return 0;
    }
    bytes = proc_listpids(PROC_ALL_PIDS, 0, pids, cap_bytes);
    if (bytes <= 0) {
        free(pids);
        return 0;
    }

    int pid_count = bytes / (int)sizeof(pid_t);
    pid_t self_pid = getpid();
    int found = 0;

    uint16_t candidate_ports[16];
    struct proc_fdinfo stack_fds[256];

    for (int i = 0; i < pid_count && found < max_ports; i++) {
        pid_t pid = pids[i];
        if (pid <= 1 || pid == self_pid) {
            continue;
        }

        int fd_bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, stack_fds, (int)sizeof(stack_fds));
        struct proc_fdinfo *fds = stack_fds;
        int heap_alloc = 0;

        if (fd_bytes == (int)sizeof(stack_fds)) {
            int needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, NULL, 0);
            if (needed > (int)sizeof(stack_fds) && needed <= 65536) {
                fds = (struct proc_fdinfo *)malloc((size_t)needed);
                if (fds) {
                    heap_alloc = 1;
                    fd_bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, fds, needed);
                }
            }
        }
        if (fd_bytes <= 0) {
            if (heap_alloc) free(fds);
            continue;
        }

        int fd_count = fd_bytes / (int)sizeof(struct proc_fdinfo);
        int has_mdns_5353 = 0;
        int cand_count = 0;

        for (int j = 0; j < fd_count; j++) {
            if (fds[j].proc_fdtype != PROX_FDTYPE_SOCKET) {
                continue;
            }
            struct socket_fdinfo si;
            int n = proc_pidfdinfo(pid, fds[j].proc_fd, PROC_PIDFDSOCKETINFO, &si, (int)sizeof(si));
            if (n < (int)sizeof(si)) {
                continue;
            }
            if (si.psi.soi_type != SOCK_DGRAM) {
                continue;
            }
            if (si.psi.soi_kind != SOCKINFO_IN) {
                continue;
            }

            uint16_t lport = ntohs((uint16_t)si.psi.soi_proto.pri_in.insi_lport);
            uint16_t fport = ntohs((uint16_t)si.psi.soi_proto.pri_in.insi_fport);
            if (lport == 5353) {
                has_mdns_5353 = 1;
            } else if (lport > 0 && fport == 0 && si.psi.soi_family == AF_INET) {
                uint32_t laddr = si.psi.soi_proto.pri_in.insi_laddr.ina_46.i46a_addr4.s_addr;
                if (laddr == upstream_ip_nbo && cand_count < 16) {
                    candidate_ports[cand_count++] = lport;
                }
            }
        }

        if (heap_alloc) {
            free(fds);
        }

        if (has_mdns_5353 && cand_count > 0) {
            for (int c = 0; c < cand_count && found < max_ports; c++) {
                uint16_t p = candidate_ports[c];
                int dup = 0;
                for (int k = 0; k < found; k++) {
                    if (out_ports[k] == p) {
                        dup = 1;
                        break;
                    }
                }
                if (!dup) {
                    out_ports[found++] = p;
                }
            }
        }
    }

    free(pids);
    return found;
}
*/
import "C"
import (
	"encoding/binary"
	"unsafe"
)

// DiscoverMdnsAppUnicastPorts returns local UDP ports bound specifically to
// upstreamIP owned by collaboration processes that also hold a UDP :5353 socket
// (e.g. Xiaomi HyperConnect / lyra-mdns-core's en7 uni_fd).
func DiscoverMdnsAppUnicastPorts(upstreamIP [4]byte) []uint16 {
	// Convert [4]byte IPv4 to uint32 matching in_addr.s_addr memory representation
	ipNBO := binary.NativeEndian.Uint32(upstreamIP[:])
	var buf [16]C.uint16_t
	n := int(C.discover_mdns_unicast_ports(
		C.uint32_t(ipNBO),
		(*C.uint16_t)(unsafe.Pointer(&buf[0])),
		C.int(len(buf)),
	))
	if n <= 0 {
		return nil
	}
	res := make([]uint16, n)
	for i := 0; i < n; i++ {
		res[i] = uint16(buf[i])
	}
	return res
}
