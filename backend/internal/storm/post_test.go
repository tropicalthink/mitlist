package storm

import (
	"bufio"
	"bytes"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"io"
	"mime"
	"mime/multipart"
	"mime/quotedprintable"
	"net"
	"net/http"
	"net/http/httptest"
	"net/mail"
	"strings"
	"sync"
	"testing"
	"time"
)

// postbox stands where the outside world is: it takes the pushes the servers
// send to phones and the mail they send to people, and keeps both with the
// time they came, on the world's clock. Nothing leaves this machine.
type postbox struct {
	mu   sync.Mutex
	w    *world
	came []parcel
}

// parcel is one push or email.
type parcel struct {
	at    time.Time
	to    string // a phone's token, or an address
	email bool
	// A push without words is for the widgets.
	title, body string
	html        string
	data        map[string]string
}

// newPostbox opens the box and answers the settings that lead a server to it.
func newPostbox(t testing.TB) (*postbox, []string) {
	t.Helper()
	p := &postbox{}
	mux := http.NewServeMux()
	mux.HandleFunc("/token", func(rw http.ResponseWriter, _ *http.Request) {
		rw.Header().Set("Content-Type", "application/json")
		_, _ = rw.Write([]byte(`{"access_token":"t","token_type":"Bearer","expires_in":3600}`))
	})
	mux.HandleFunc("/v1/", func(rw http.ResponseWriter, r *http.Request) {
		var sent struct {
			Message struct {
				Token        string
				Notification struct{ Title, Body string }
				Data         map[string]string
			}
		}
		_ = json.NewDecoder(r.Body).Decode(&sent)
		p.keep(parcel{to: sent.Message.Token, title: sent.Message.Notification.Title, body: sent.Message.Notification.Body, data: sent.Message.Data})
		_, _ = rw.Write([]byte(`{"name":"taken"}`))
	})
	phones := httptest.NewServer(mux)
	t.Cleanup(phones.Close)

	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	der, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	account, _ := json.Marshal(map[string]string{
		"type": "service_account", "project_id": "storm", "private_key_id": "storm", "client_email": "storm@example.com", "client_id": "1",
		"private_key": string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der})), "token_uri": phones.URL + "/token",
	})

	letters, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = letters.Close() })
	go func() {
		for {
			c, err := letters.Accept()
			if err != nil {
				return
			}
			go p.postman(c)
		}
	}()
	_, port, _ := net.SplitHostPort(letters.Addr().String())
	return p, []string{
		"STORM_FCM=" + phones.URL, "FIREBASE_PROJECT_ID=storm", "FIREBASE_SERVICE_ACCOUNT_JSON=" + string(account),
		"SMTP_HOST=127.0.0.1", "SMTP_PORT=" + port, "SMTP_TLS=none", "MAIL_FROM_EMAIL=mitlist@example.com",
		"FRONTEND_URL=https://home.example.com",
	}
}

func (p *postbox) keep(one parcel) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.w != nil {
		one.at = p.w.now()
	}
	p.came = append(p.came, one)
}

// all is everything that came so far.
func (p *postbox) all() []parcel {
	p.mu.Lock()
	defer p.mu.Unlock()
	return append([]parcel(nil), p.came...)
}

// mailTo waits for the next email to an address after the first skip ones.
func (p *postbox) mailTo(t testing.TB, address string, skip int) parcel {
	t.Helper()
	for deadline := time.Now().Add(20 * time.Second); time.Now().Before(deadline); time.Sleep(20 * time.Millisecond) {
		n := 0
		for _, one := range p.all() {
			if one.email && one.to == address {
				if n == skip {
					return one
				}
				n++
			}
		}
	}
	t.Fatalf("no email number %d to %s", skip+1, address)
	return parcel{}
}

// postman speaks as much SMTP as net/smtp needs.
func (p *postbox) postman(c net.Conn) {
	defer c.Close()
	in := bufio.NewReader(c)
	say := func(line string) { _, _ = io.WriteString(c, line+"\r\n") }
	say("220 storm")
	to := ""
	for {
		line, err := in.ReadString('\n')
		if err != nil {
			return
		}
		switch verb := strings.ToUpper(strings.TrimSpace(line)); {
		case strings.HasPrefix(verb, "RCPT TO:"):
			to = strings.Trim(strings.TrimSpace(line)[len("RCPT TO:"):], "<> ")
			say("250 ok")
		case verb == "DATA":
			say("354 go on")
			var raw bytes.Buffer
			for {
				line, err := in.ReadString('\n')
				if err != nil {
					return
				}
				if line == ".\r\n" {
					break
				}
				raw.WriteString(strings.TrimPrefix(line, "."))
			}
			p.keep(letter(to, raw.Bytes()))
			say("250 taken")
		case verb == "QUIT":
			say("221 bye")
			return
		default:
			say("250 ok")
		}
	}
}

// letter reads a message as a mail app does.
func letter(to string, raw []byte) parcel {
	out := parcel{to: to, email: true, data: map[string]string{}}
	msg, err := mail.ReadMessage(bytes.NewReader(raw))
	if err != nil {
		out.body = string(raw)
		return out
	}
	out.title, _ = new(mime.WordDecoder).DecodeHeader(msg.Header.Get("Subject"))
	for _, name := range []string{"List-Unsubscribe", "From"} {
		out.data[name] = msg.Header.Get(name)
	}
	var open func(kind, encoding string, body io.Reader)
	open = func(kind, encoding string, body io.Reader) {
		media, params, _ := mime.ParseMediaType(kind)
		if strings.HasPrefix(media, "multipart/") {
			parts := multipart.NewReader(body, params["boundary"])
			for {
				part, err := parts.NextRawPart()
				if err != nil {
					return
				}
				open(part.Header.Get("Content-Type"), part.Header.Get("Content-Transfer-Encoding"), part)
			}
		}
		if strings.EqualFold(encoding, "quoted-printable") {
			body = quotedprintable.NewReader(body)
		}
		text, _ := io.ReadAll(body)
		if media == "text/html" {
			out.html = string(text)
		} else {
			out.body = strings.ReplaceAll(string(text), "\r\n", "\n")
		}
	}
	open(msg.Header.Get("Content-Type"), msg.Header.Get("Content-Transfer-Encoding"), msg.Body)
	return out
}
