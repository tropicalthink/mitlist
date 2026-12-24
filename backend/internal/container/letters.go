package container

import (
	"sync"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

type lettersOnce struct {
	once    sync.Once
	letters *services.Letters
}

// Letters returns the mails and pushes that must arrive. main connects what
// words them (SetNotices) and runs them; a test that only asks for codes
// needs neither.
func (c *Container) Letters() *services.Letters {
	c.lettersOnce.once.Do(func() {
		c.lettersOnce.letters = services.NewLetters(
			repositories.NewLetterRepository(c.db), c.UserRepo(), c.Mail(), c.cfg.SecretKey, c.cfg.FrontendURL)
	})
	return c.lettersOnce.letters
}
