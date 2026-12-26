package watch

import "strings"

// Title names what is watched in plain English, for a report, the doctor and
// the log.
func (s Service) Title() string {
	if name, ok := titles[s]; ok {
		return name
	}
	if job, ok := strings.CutPrefix(string(s), jobPrefix); ok {
		return "the job " + job
	}
	return string(s)
}

var titles = map[Service]string{
	MailSES:                    "email through Amazon SES",
	MailSMTP:                   "email through the SMTP server",
	MailSendGrid:               "email through SendGrid",
	MailBrevo:                  "email through Brevo",
	PushFCM:                    "notifications through Firebase",
	PushAPNs:                   "iPhone widgets through Apple",
	PushRelay:                  "notifications through the push relay",
	PushWeb:                    "browser notifications",
	Turnstile:                  "the browser guest check (Turnstile)",
	AppCheck:                   "the phone guest check (App Check)",
	Storage:                    "file storage",
	SignInGoogle:               "sign-in with Google",
	SignInApple:                "sign-in with Apple",
	FXRates:                    "exchange rates",
	YouTube:                    "recipes from YouTube",
	FlareSolverr:               "recipe pages through FlareSolverr",
	ErrorReports:               "error reports",
	Backups:                    "backups",
	Disk:                       "the server's disk",
	GateGuestPhone.Service():   "starting as a guest on a phone",
	GateGuestWeb.Service():     "starting as a guest in a browser",
	GateEmailProven.Service():  "proving an email address with its code",
	GateSignInPass.Service():   "signing in with a password",
	GateSignInGoogle.Service(): "signing in with Google",
	GateSignInApple.Service():  "signing in with Apple",
	GateRefresh.Service():      "staying signed in",
	GateUpload.Service():       "uploading a photo",
	GatePush.Service():         "a notification reaching a phone",
}

// Why says what a kind of failure means, to go after the title.
func (k Kind) Why() string {
	switch k {
	case Credentials:
		return "our key, secret or password is not accepted"
	case Permission:
		return "we are known there but not allowed to do this"
	case Paused:
		return "our account there is paused"
	case Quota:
		return "our allowance there is used up"
	case Unreachable:
		return "it does not answer"
	case Refused:
		return "it refuses what we ask"
	case Failed:
		return "it fails"
	case Missing:
		return "it has not run when it should have"
	case Full:
		return "there is hardly any room left"
	case Nobody:
		return "people try and hardly anyone gets through"
	case Silent:
		return "nobody even tries any more, where people always did"
	}
	return string(k)
}

// Minor reports whether people hardly notice this one missing: it is told
// like the others, but does not turn the state monitoring reads to "down".
func (s Service) Minor() bool {
	return s == FXRates || s == YouTube || s == FlareSolverr
}

// Gate reports whether this is a gate (gates.go) and not a service or job.
func (s Service) Gate() bool { return strings.HasPrefix(string(s), gatePrefix) }

// JobName is the scheduled job this stands for, or empty.
func (s Service) JobName() string {
	name, ok := strings.CutPrefix(string(s), jobPrefix)
	if !ok {
		return ""
	}
	return name
}
