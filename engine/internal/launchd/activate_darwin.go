//go:build darwin

package launchd

/*
#include <launch.h>
#include <stdlib.h>
*/
import "C"

import (
	"errors"
	"fmt"
	"net"
	"os"
	"unsafe"
)

// ActivateSocket retrieves a pre-bound Unix socket listener passed by macOS launchd
// via Socket Activation (plist Sockets dictionary key "Listeners").
func ActivateSocket(name string) (net.Listener, error) {
	cName := C.CString(name)
	defer C.free(unsafe.Pointer(cName))

	var fds *C.int
	var cnt C.size_t

	rc := C.launch_activate_socket(cName, &fds, &cnt)
	if rc != 0 {
		return nil, fmt.Errorf("launch_activate_socket(%q) failed: errno=%d", name, int(rc))
	}
	defer C.free(unsafe.Pointer(fds))

	if cnt == 0 || fds == nil {
		return nil, errors.New("launchd returned zero socket descriptors")
	}

	fdSlice := unsafe.Slice(fds, int(cnt))
	f := os.NewFile(uintptr(fdSlice[0]), "launchd-"+name)
	if f == nil {
		return nil, errors.New("failed to wrap launchd socket fd")
	}
	defer f.Close()

	ln, err := net.FileListener(f)
	if err != nil {
		return nil, fmt.Errorf("net.FileListener failed: %w", err)
	}
	return ln, nil
}
