//go:build !unix

package disk

import "errors"

// Space does nothing here: the images run on Linux.
func Space(string) (free, total int64, err error) {
	return 0, 0, errors.New("disk space is not known on this system")
}
