//go:build darwin

package pcapdiag

import (
	"encoding/binary"
	"fmt"
	"os"
	"strings"
	"sync"
	"time"
	"unsafe"

	"golang.org/x/sys/unix"
)

const (
	DefaultPcapPath = "/tmp/tunbridge-capture.pcap"
	pcapSnapLen     = 512
	maxRingSummaries = 150
	maxPcapFileBytes = 10 * 1024 * 1024 // Hard 10 MiB disk cap (zero runaway disk risk)
)

type Manager struct {
	mu              sync.Mutex
	capturing       bool
	cfg             CaptureConfig
	startedAt       time.Time
	stoppedElapsed  int
	capturedPackets int
	capturedBytes   uint64
	pcapPath        string
	ring            []PacketSummary
	bpfFD           int
	stopCh          chan struct{}
	doneCh          chan struct{}
}

func NewManager() *Manager {
	return &Manager{
		bpfFD:    -1,
		pcapPath: DefaultPcapPath,
	}
}

func (m *Manager) IsCapturing() bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.capturing
}

func (m *Manager) Start(cfg CaptureConfig) Status {
	m.Stop()

	iface := strings.TrimSpace(cfg.Interface)
	if iface == "" {
		iface = "bridge100"
	}
	cfg.Interface = iface
	if cfg.MaxPackets <= 0 || cfg.MaxPackets > 10000 {
		cfg.MaxPackets = 5000
	}
	if cfg.DurationSec <= 0 || cfg.DurationSec > 300 {
		cfg.DurationSec = 60
	}
	if cfg.Protocol == "" {
		cfg.Protocol = "all"
	}

	fd, bufLen, dlt, err := openBPFDevice(iface)
	if err != nil {
		return Status{
			OK:      false,
			Message: fmt.Sprintf("打开网卡 %s BPF 抓包失败: %v", iface, err),
		}
	}

	pcapFile, err := createPcapFile(DefaultPcapPath, dlt)
	if err != nil {
		_ = unix.Close(fd)
		return Status{
			OK:      false,
			Message: fmt.Sprintf("创建临时 PCAP 文件失败: %v", err),
		}
	}

	stopCh := make(chan struct{})
	doneCh := make(chan struct{})

	m.mu.Lock()
	m.capturing = true
	m.cfg = cfg
	m.startedAt = time.Now()
	m.stoppedElapsed = 0
	m.capturedPackets = 0
	m.capturedBytes = 24
	m.pcapPath = DefaultPcapPath
	m.ring = make([]PacketSummary, 0, maxRingSummaries)
	m.bpfFD = fd
	m.stopCh = stopCh
	m.doneCh = doneCh
	st := m.statusLocked(true, fmt.Sprintf("已开始在 %s 抓包（上限 %d 包 / 10MB / %ds 自动停止）", iface, cfg.MaxPackets, cfg.DurationSec))
	m.mu.Unlock()

	go m.captureLoop(fd, bufLen, dlt, pcapFile, cfg, stopCh, doneCh)
	return st
}

func (m *Manager) Stop() Status {
	m.mu.Lock()
	if !m.capturing {
		st := m.statusLocked(true, "抓包已处于停止状态")
		m.mu.Unlock()
		return st
	}
	stopCh := m.stopCh
	doneCh := m.doneCh
	fd := m.bpfFD
	m.bpfFD = -1
	m.mu.Unlock()

	close(stopCh)
	if fd >= 0 {
		_ = unix.Close(fd)
	}
	<-doneCh

	m.mu.Lock()
	defer m.mu.Unlock()
	return m.statusLocked(true, fmt.Sprintf("抓包已停止，共捕获 %d 个匹配报文", m.capturedPackets))
}

func (m *Manager) Clear() Status {
	m.Stop()
	m.mu.Lock()
	defer m.mu.Unlock()
	m.capturedPackets = 0
	m.capturedBytes = 0
	m.stoppedElapsed = 0
	m.ring = nil
	_ = os.Remove(DefaultPcapPath)
	return m.statusLocked(true, "已清空抓包缓存与临时 PCAP 文件")
}

func (m *Manager) SnapshotStatus() Status {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.statusLocked(true, "ok")
}

func (m *Manager) statusLocked(ok bool, msg string) Status {
	elapsed := m.stoppedElapsed
	if m.capturing && !m.startedAt.IsZero() {
		elapsed = int(time.Since(m.startedAt).Seconds())
	}
	packetsCopy := make([]PacketSummary, len(m.ring))
	copy(packetsCopy, m.ring)

	pcapExists := false
	if info, err := os.Stat(m.pcapPath); err == nil && info.Size() > 24 {
		pcapExists = true
	}

	return Status{
		OK:              ok,
		Capturing:       m.capturing,
		Interface:       m.cfg.Interface,
		FilterSummary:   formatFilterSummary(m.cfg),
		CapturedPackets: m.capturedPackets,
		CapturedBytes:   m.capturedBytes,
		PcapFilePath:    ifThenString(pcapExists, m.pcapPath, ""),
		ElapsedSec:      elapsed,
		Packets:         packetsCopy,
		Message:         msg,
	}
}

func (m *Manager) captureLoop(
	fd int,
	bufLen int,
	dlt uint32,
	pcapFile *os.File,
	cfg CaptureConfig,
	stopCh <-chan struct{},
	doneCh chan<- struct{},
) {
	defer func() {
		_ = recover()
		_ = pcapFile.Sync()
		_ = pcapFile.Close()
		_ = unix.Close(fd)
		m.mu.Lock()
		if m.capturing {
			m.stoppedElapsed = int(time.Since(m.startedAt).Seconds())
			m.capturing = false
		}
		m.bpfFD = -1
		m.mu.Unlock()
		close(doneCh)
	}()

	deadline := time.Now().Add(time.Duration(cfg.DurationSec) * time.Second)
	buf := make([]byte, bufLen)
	var recHdr [16]byte

	for {
		select {
		case <-stopCh:
			return
		default:
		}
		if time.Now().After(deadline) {
			return
		}

		n, err := unix.Read(fd, buf)
		if err != nil {
			if err == unix.EINTR || err == unix.EAGAIN {
				continue
			}
			return
		}
		if n <= 0 {
			continue
		}

		offset := 0
		for offset+18 <= n {
			sec := binary.LittleEndian.Uint32(buf[offset : offset+4])
			usec := binary.LittleEndian.Uint32(buf[offset+4 : offset+8])
			caplen := int(binary.LittleEndian.Uint32(buf[offset+8 : offset+12]))
			datalen := int(binary.LittleEndian.Uint32(buf[offset+12 : offset+16]))
			hdrlen := int(binary.LittleEndian.Uint16(buf[offset+16 : offset+18]))

			if hdrlen < 18 || caplen <= 0 || offset+hdrlen+caplen > n {
				break
			}
			frame := buf[offset+hdrlen : offset+hdrlen+caplen]
			offset += bpfWordAlign(hdrlen + caplen)

			ts := time.Unix(int64(sec), int64(usec)*1000)
			summary, matched := DissectAndFilter(frame, datalen, dlt, ts, cfg)
			if !matched {
				continue
			}

			savedFrame := frame
			if len(savedFrame) > pcapSnapLen {
				savedFrame = savedFrame[:pcapSnapLen]
			}

			binary.LittleEndian.PutUint32(recHdr[0:4], sec)
			binary.LittleEndian.PutUint32(recHdr[4:8], usec)
			binary.LittleEndian.PutUint32(recHdr[8:12], uint32(len(savedFrame)))
			binary.LittleEndian.PutUint32(recHdr[12:16], uint32(datalen))

			_, _ = pcapFile.Write(recHdr[:])
			_, _ = pcapFile.Write(savedFrame)

			m.mu.Lock()
			m.capturedPackets++
			m.capturedBytes += uint64(16 + len(savedFrame))
			summary.Seq = m.capturedPackets
			if len(m.ring) >= maxRingSummaries {
				copy(m.ring, m.ring[1:])
				m.ring[len(m.ring)-1] = summary
			} else {
				m.ring = append(m.ring, summary)
			}
			reachedCap := m.capturedPackets >= cfg.MaxPackets || m.capturedBytes >= maxPcapFileBytes
			m.mu.Unlock()

			if reachedCap {
				return
			}
		}
	}
}

func bpfWordAlign(x int) int {
	return (x + 3) &^ 3
}

func createPcapFile(path string, dlt uint32) (*os.File, error) {
	_ = os.Remove(path)
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0644)
	if err != nil {
		return nil, err
	}
	_ = os.Chmod(path, 0644)

	var hdr [24]byte
	binary.LittleEndian.PutUint32(hdr[0:4], 0xa1b2c3d4) // magic (microsecond pcap)
	binary.LittleEndian.PutUint16(hdr[4:6], 2)          // major
	binary.LittleEndian.PutUint16(hdr[6:8], 4)          // minor
	binary.LittleEndian.PutUint32(hdr[8:12], 0)         // thiszone
	binary.LittleEndian.PutUint32(hdr[12:16], 0)        // sigfigs
	binary.LittleEndian.PutUint32(hdr[16:20], pcapSnapLen)
	binary.LittleEndian.PutUint32(hdr[20:24], dlt)
	if _, err := f.Write(hdr[:]); err != nil {
		_ = f.Close()
		return nil, err
	}
	return f, nil
}

type ifreqName struct {
	Name [16]byte
	Pad  [16]byte
}

func openBPFDevice(ifName string) (fd int, bufLen int, dlt uint32, err error) {
	fd = -1
	for i := 0; i < 64; i++ {
		dev := fmt.Sprintf("/dev/bpf%d", i)
		f, openErr := unix.Open(dev, unix.O_RDONLY, 0)
		if openErr == nil {
			fd = f
			break
		}
	}
	if fd < 0 {
		return -1, 0, 0, fmt.Errorf("no available /dev/bpf* device")
	}

	reqLen := uint32(65536)
	_, _, _ = unix.Syscall(unix.SYS_IOCTL, uintptr(fd), unix.BIOCSBLEN, uintptr(unsafe.Pointer(&reqLen)))

	var ifr ifreqName
	copy(ifr.Name[:], ifName)
	if _, _, errno := unix.Syscall(unix.SYS_IOCTL, uintptr(fd), unix.BIOCSETIF, uintptr(unsafe.Pointer(&ifr))); errno != 0 {
		_ = unix.Close(fd)
		return -1, 0, 0, fmt.Errorf("BIOCSETIF(%s): %v", ifName, errno)
	}

	imm := uint32(1)
	_, _, _ = unix.Syscall(unix.SYS_IOCTL, uintptr(fd), unix.BIOCIMMEDIATE, uintptr(unsafe.Pointer(&imm)))

	tv := unix.Timeval{Sec: 0, Usec: 200_000}
	_, _, _ = unix.Syscall(unix.SYS_IOCTL, uintptr(fd), unix.BIOCSRTIMEOUT, uintptr(unsafe.Pointer(&tv)))

	var actualLen uint32
	if _, _, errno := unix.Syscall(unix.SYS_IOCTL, uintptr(fd), unix.BIOCGBLEN, uintptr(unsafe.Pointer(&actualLen))); errno != 0 || actualLen == 0 {
		actualLen = 65536
	}

	var rawDLT uint32
	if _, _, errno := unix.Syscall(unix.SYS_IOCTL, uintptr(fd), unix.BIOCGDLT, uintptr(unsafe.Pointer(&rawDLT))); errno != 0 {
		rawDLT = DLTEn10MB
	}
	return fd, int(actualLen), rawDLT, nil
}

func formatFilterSummary(cfg CaptureConfig) string {
	var parts []string
	if cfg.Interface != "" {
		parts = append(parts, cfg.Interface)
	}
	if cfg.Protocol != "" && strings.ToLower(cfg.Protocol) != "all" {
		parts = append(parts, strings.ToUpper(cfg.Protocol))
	}
	if strings.TrimSpace(cfg.ClientIP) != "" {
		parts = append(parts, "host "+strings.TrimSpace(cfg.ClientIP))
	}
	if cfg.Port > 0 {
		parts = append(parts, fmt.Sprintf("port %d", cfg.Port))
	}
	if len(parts) == 0 {
		return "全部报文"
	}
	return strings.Join(parts, " • ")
}

func ifThenString(cond bool, a, b string) string {
	if cond {
		return a
	}
	return b
}
