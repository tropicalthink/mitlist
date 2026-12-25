package container

import (
	appcheckservice "github.com/mitlist-app/mitlist/internal/services/appcheck"
	oauthclient "github.com/mitlist-app/mitlist/internal/services/oauth"
	turnstileservice "github.com/mitlist-app/mitlist/internal/services/turnstile"

	"github.com/mitlist-app/mitlist/internal/services"
)

// WatchServices says which outside services this server is set up to use and
// how each is asked, harmlessly, whether it works (internal/watch). One that
// is not set up is not watched. A new service gets a Watch and a line here.
func (c *Container) WatchServices() {
	c.Mail().Watch()
	c.Storage().Watch()
	c.Push().Watch()              // browsers
	c.WidgetRefreshNotifier()     // builds the widgets' way to Apple, which watches itself
	if c.cfg.PushRelayURL != "" { // phones: the relay, else Firebase
		if relay := c.PushRelay(); relay != nil {
			relay.Watch()
		}
	} else if fcm, ok := c.mobilePush().(interface{ Watch() }); ok {
		fcm.Watch()
	}
	turnstileservice.New(c.cfg).Watch()
	if v, err := appcheckservice.New(c.cfg); err == nil { // an error ends the start (cmd/api)
		v.Watch()
	}
	oauthclient.NewGoogleClient(c.cfg).Watch()
	oauthclient.NewAppleClient(c.cfg).Watch()
	c.FxService().Watch()
	services.NewRecipeScrapingService().Watch()
}
