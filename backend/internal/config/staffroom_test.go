package config

import (
	"strings"
	"testing"
)

func TestStaffroomKeys(t *testing.T) {
	const a, b = "J50qIcX9QVhDN/l4lYE4Fsqh5QUDdGGeBOHXk801lMU=", "J50qIcX9QVhDN_l4lYE4Fsqh5QUDdGGeBOHXk801lMU"
	for setting, want := range map[string]int{"": 0, " ": 0, a: 1, a + ", " + b: 2} {
		keys, err := (&Config{StaffroomPublicKey: setting}).StaffroomKeys()
		if err != nil || len(keys) != want {
			t.Errorf("%q: %d keys, %v", setting, len(keys), err)
		}
	}
	for _, bad := range []string{"nonsense", a[:20], "LS0tLS1CRUdJTiBQVUJMSUMgS0VZLS0tLS0="} {
		_, err := (&Config{StaffroomPublicKey: bad}).StaffroomKeys()
		if err == nil {
			t.Errorf("%q was taken", bad)
		} else if strings.Contains(err.Error(), bad) {
			t.Errorf("the error repeats what was set: a private key pasted here by mistake would be in the log")
		}
	}
}
