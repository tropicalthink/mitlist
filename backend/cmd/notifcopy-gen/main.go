// Command notifcopy-gen writes internal/notifcopy/catalog_gen.go from the
// app's translations. Run it from backend/ after changing a notification
// string in frontend/lib/l10n:
//
//	go run ./cmd/notifcopy-gen
package main

import (
	"log"
	"os"
	"path/filepath"

	"github.com/mitlist-app/mitlist/internal/notifcopy"
)

func main() {
	source, err := notifcopy.Generate(filepath.Join("..", "frontend", "lib", "l10n"))
	if err != nil {
		log.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join("internal", "notifcopy", "catalog_gen.go"), source, 0o644); err != nil {
		log.Fatal(err)
	}
}
