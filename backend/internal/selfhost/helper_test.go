package selfhost

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

// helper runs a line of shell inside selfhost/mitlist, the script people run,
// with a Docker that only notes what it is asked.
func helper(t *testing.T, dir, line string) (string, error) {
	t.Helper()
	script, err := os.ReadFile("../../../selfhost/mitlist")
	require.NoError(t, err)
	functions, _, ok := strings.Cut(string(script), "\ncase \"${1:-help}\" in\n")
	require.True(t, ok)
	require.NoError(t, os.WriteFile(filepath.Join(dir, "helper"), []byte(functions+"\n"+line+"\n"), 0o755))
	bin := filepath.Join(dir, "bin")
	require.NoError(t, os.MkdirAll(bin, 0o755))
	require.NoError(t, os.WriteFile(filepath.Join(bin, "docker"), []byte(`#!/bin/sh
case "$*" in
"image inspect"*) printf 'sha256:new\nsha256:back\n' ;;
"image ls"*) printf 'sha256:new latest\nsha256:new 1.4.0\nsha256:back 1.3.0\nsha256:old 1.2.0\nsha256:older <none>\n' ;;
"image rm"*) echo "$3" >>removed ;;
esac
`), 0o755))
	cmd := exec.Command("sh", "./helper")
	cmd.Dir = dir
	cmd.Env = []string{"PATH=" + bin + ":" + os.Getenv("PATH"), "HOME=" + dir}
	out, err := cmd.CombinedOutput()
	return string(out), err
}

// On a full disk the helper cannot write .env. It says so and leaves the
// settings, the database's password among them, as they were.
func TestAFullDiskCostsNoSettings(t *testing.T) {
	if _, err := os.Stat("/dev/full"); err != nil {
		t.Skip("needs /dev/full")
	}
	const settings = "MITLIST_URL=http://192.168.1.20:8080\nPOSTGRES_PASSWORD=secret\nMITLIST_TAG=1.3.0\n"
	for _, line := range []string{`set_env MITLIST_TAG ""`, `set_env MITLIST_TAG latest`} {
		dir := t.TempDir()
		require.NoError(t, os.WriteFile(filepath.Join(dir, ".env"), []byte(settings), 0o600))
		require.NoError(t, os.Symlink("/dev/full", filepath.Join(dir, ".env.new")))
		out, err := helper(t, dir, line)
		require.Error(t, err, line)
		require.Contains(t, out, "disk full")
		kept, err := os.ReadFile(filepath.Join(dir, ".env"))
		require.NoError(t, err)
		require.Equal(t, settings, string(kept), line)

		out, err = helper(t, dir, line) // and with room it works
		require.NoError(t, err, out)
	}
}

// After an update the version in use and the one to go back to stay; older
// ones of the same image go. An image built on this machine is left alone.
func TestAnUpdateKeepsOneVersionToGoBackTo(t *testing.T) {
	dir := t.TempDir()
	out, err := helper(t, dir, "sweep ghcr.io/tropicalthink/mitlist latest 1.3.0")
	require.NoError(t, err, out)
	removed, err := os.ReadFile(filepath.Join(dir, "removed"))
	require.NoError(t, err)
	require.Equal(t, "ghcr.io/tropicalthink/mitlist:1.2.0\nsha256:older\n", string(removed))
	require.Contains(t, out, "1.2.0")

	dir = t.TempDir()
	_, err = helper(t, dir, "sweep mitlist latest 1.3.0")
	require.NoError(t, err)
	_, err = os.Stat(filepath.Join(dir, "removed"))
	require.ErrorIs(t, err, os.ErrNotExist)
}
