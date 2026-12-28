//go:build darwin

package tunnel

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"os/exec"
	"strings"
	"sync/atomic"

	"golang.org/x/sys/unix"
)

const (
	utunControlName = "com.apple.net.utun_control"
	sysProtoControl = 2
	utunOptIfname   = 2
	utunLocalIP     = "10.255.255.1"
	utunPeerIP      = "10.255.255.2"
	utunMTU         = 1400
)

type UtunDevice struct {
	Name   string
	fd     int
	closed atomic.Bool
}

// OpenUtun opens a kernel-assigned macOS utun interface bound to this process's
// file descriptor. When the process exits (or is SIGKILL'd), macOS automatically
// destroys the interface with zero residue.
func OpenUtun() (*UtunDevice, error) {
	fd, err := unix.Socket(unix.AF_SYSTEM, unix.SOCK_DGRAM, sysProtoControl)
	if err != nil {
		return nil, fmt.Errorf("socket(AF_SYSTEM) failed: %w", err)
	}

	ctlInfo := &unix.CtlInfo{}
	copy(ctlInfo.Name[:], utunControlName)
	if err := unix.IoctlCtlInfo(fd, ctlInfo); err != nil {
		_ = unix.Close(fd)
		return nil, fmt.Errorf("ioctl(CTLIOCGINFO) failed: %w", err)
	}

	sc := &unix.SockaddrCtl{
		ID:   ctlInfo.Id,
		Unit: 0,
	}
	if err := unix.Connect(fd, sc); err != nil {
		_ = unix.Close(fd)
		return nil, fmt.Errorf("connect(utun) failed: %w", err)
	}

	ifName, err := unix.GetsockoptString(fd, sysProtoControl, utunOptIfname)
	if err != nil {
		_ = unix.Close(fd)
		return nil, fmt.Errorf("getsockopt(UTUN_OPT_IFNAME) failed: %w", err)
	}
	ifName = strings.TrimRight(ifName, "\x00")
	if ifName == "" {
		_ = unix.Close(fd)
		return nil, errors.New("kernel returned empty utun interface name")
	}

	if err := unix.SetNonblock(fd, true); err != nil {
		_ = unix.Close(fd)
		return nil, fmt.Errorf("setnonblock(utun) failed: %w", err)
	}

	if err := configureUtunInterface(ifName); err != nil {
		_ = unix.Close(fd)
		return nil, err
	}

	return &UtunDevice{
		Name: ifName,
		fd:   fd,
	}, nil
}

func configureUtunInterface(ifName string) error {
	cmd := exec.Command(
		"/sbin/ifconfig",
		ifName,
		"inet",
		utunLocalIP,
		utunPeerIP,
		"mtu",
		fmt.Sprintf("%d", utunMTU),
		"up",
	)
	if out, err := cmd.CombinedOutput(); err != nil {
		return fmt.Errorf("ifconfig %s up failed: %w (%s)", ifName, err, strings.TrimSpace(string(out)))
	}
	return nil
}

// ReadPacket waits up to 150ms via poll(2) so cancellation/Close NEVER deadlocks on macOS utun.
func (u *UtunDevice) ReadPacket(ctx context.Context, buf []byte) ([]byte, uint32, error) {
	pfd := []unix.PollFd{{
		Fd:     int32(u.fd),
		Events: unix.POLLIN,
	}}
	for {
		if ctx.Err() != nil || u.closed.Load() {
			return nil, 0, context.Canceled
		}
		nReady, err := unix.Poll(pfd, 150)
		if err != nil {
			if errors.Is(err, unix.EINTR) {
				continue
			}
			return nil, 0, err
		}
		if nReady == 0 {
			continue
		}
		if pfd[0].Revents&(unix.POLLERR|unix.POLLHUP|unix.POLLNVAL) != 0 {
			return nil, 0, errors.New("utun fd closed")
		}
		n, err := unix.Read(u.fd, buf)
		if err != nil {
			if errors.Is(err, unix.EAGAIN) || errors.Is(err, unix.EWOULDBLOCK) || errors.Is(err, unix.EINTR) {
				continue
			}
			return nil, 0, err
		}
		if n <= 4 {
			return nil, 0, nil
		}
		family := binary.BigEndian.Uint32(buf[:4])
		return buf[4:n], family, nil
	}
}

// WritePacket writes one IP packet to utun with the 4-byte macOS AF header prepended.
func (u *UtunDevice) WritePacket(pkt []byte, family uint32) error {
	if u.closed.Load() {
		return errors.New("utun closed")
	}
	frame := make([]byte, 4+len(pkt))
	binary.BigEndian.PutUint32(frame[:4], family)
	copy(frame[4:], pkt)
	_, err := unix.Write(u.fd, frame)
	return err
}

func (u *UtunDevice) Close() error {
	if u == nil {
		return nil
	}
	if u.closed.Swap(true) {
		return nil
	}
	return unix.Close(u.fd)
}
