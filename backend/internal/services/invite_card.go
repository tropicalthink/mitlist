package services

import (
	"context"
	"errors"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/notifcopy"
)

// InviteCard is what a chat shows for an invite's link, in the inviter's
// language: who invites to which household, which the public preview tells
// whoever holds the code anyway. A code that opens nothing, or no longer,
// says so. A spoken code is never looked up here: a chat's servers fetch
// links for everyone, so nobody could be held to a number of guesses.
func (s *GroupService) InviteCard(ctx context.Context, code, language string) (title, body, lang string, err error) {
	var inviter, household string
	if !IsSpokenInviteCode(NormalizeInviteCode(code)) {
		view, err := s.viewInvite(ctx, code, nil)
		var gone *api.NotFoundError
		if err != nil && !errors.As(err, &gone) {
			return "", "", "", err
		}
		if err == nil {
			if view.Language != nil && *view.Language != "" {
				language = *view.Language
			}
			if inviteStatus(view.Invite) == models.InviteStatusValid {
				household = view.GroupName
				if view.Inviter != nil {
					inviter = *view.Inviter
				}
			}
		}
	}
	title, body, lang = notifcopy.InviteCard(language, inviter, household)
	return title, body, lang, nil
}
