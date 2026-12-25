package middleware

import (
	"compress/gzip"
	"io"
	"net/http"
	"runtime"
	"strconv"
	"strings"
)

const (
	// gzipFrom is the size from which an answer is compressed: a smaller one
	// fits in the packet it travels in either way.
	gzipFrom = 1024
	// gzipLevel 3 takes two thirds of the time of level 5 and its answers
	// are 4 % larger.
	gzipLevel = 3
)

// gzipWriters are compressors nobody is using. Each holds about a megabyte,
// so they are kept, one for each core, instead of made anew for an answer.
var gzipWriters = make(chan *gzip.Writer, runtime.GOMAXPROCS(0))

// Gzip compresses JSON for clients that accept it: a self-host may have no
// proxy doing it. Anything else, and an answer that already carries an
// encoding, passes through as it is.
func Gzip(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodHead || !acceptsGzip(r.Header) {
			next.ServeHTTP(w, r)
			return
		}
		gw := &gzipAnswer{ResponseWriter: w}
		next.ServeHTTP(gw, r)
		// Not after a panic: what was held back is then dropped, and the
		// answer is the error.
		gw.finish()
	})
}

func acceptsGzip(header http.Header) bool {
	for _, value := range header.Values("Accept-Encoding") {
		for part := range strings.SplitSeq(value, ",") {
			name, params, _ := strings.Cut(strings.TrimSpace(part), ";")
			if !strings.EqualFold(strings.TrimSpace(name), "gzip") {
				continue
			}
			q, weighted := strings.CutPrefix(strings.ReplaceAll(params, " ", ""), "q=")
			if weight, err := strconv.ParseFloat(q, 64); !weighted || err != nil || weight > 0 {
				return true
			}
		}
	}
	return false
}

// gzipAnswer holds a JSON answer back until it is worth compressing or
// complete.
type gzipAnswer struct {
	http.ResponseWriter
	held   []byte
	status int // of the answer held back, 0 when none is
	passes bool
	gz     *gzip.Writer
}

func (w *gzipAnswer) WriteHeader(status int) {
	if w.passes || w.status != 0 {
		return // the first one stands
	}
	if status < 200 {
		w.ResponseWriter.WriteHeader(status)
		return
	}
	header := w.Header()
	json := strings.HasPrefix(header.Get("Content-Type"), "application/json")
	if json {
		header.Add("Vary", "Accept-Encoding")
	}
	if !json || header.Get("Content-Encoding") != "" || status == http.StatusNoContent || status == http.StatusNotModified {
		w.passes = true
		w.ResponseWriter.WriteHeader(status)
		return
	}
	w.status = status
}

func (w *gzipAnswer) Write(b []byte) (int, error) {
	if !w.passes && w.status == 0 {
		w.WriteHeader(http.StatusOK)
	}
	switch {
	case w.passes:
		return w.ResponseWriter.Write(b)
	case w.gz != nil:
		return w.gz.Write(b)
	case len(w.held)+len(b) < gzipFrom:
		w.held = append(w.held, b...)
		return len(b), nil
	}
	w.Header().Set("Content-Encoding", "gzip")
	w.Header().Del("Content-Length")
	w.ResponseWriter.WriteHeader(w.status)
	select {
	case w.gz = <-gzipWriters:
		w.gz.Reset(w.ResponseWriter)
	default:
		w.gz, _ = gzip.NewWriterLevel(w.ResponseWriter, gzipLevel)
	}
	if len(w.held) > 0 {
		if _, err := w.gz.Write(w.held); err != nil {
			return 0, err
		}
		w.held = nil
	}
	return w.gz.Write(b)
}

// Flush sends what there is so far.
func (w *gzipAnswer) Flush() {
	if w.gz != nil {
		_ = w.gz.Flush()
	} else if w.status != 0 {
		w.pass()
	}
	_ = http.NewResponseController(w.ResponseWriter).Flush()
}

// pass sends what is held back as it is.
func (w *gzipAnswer) pass() {
	w.passes = true
	w.ResponseWriter.WriteHeader(w.status)
	if len(w.held) > 0 {
		_, _ = w.ResponseWriter.Write(w.held)
		w.held = nil
	}
}

func (w *gzipAnswer) finish() {
	if w.gz == nil {
		if !w.passes && w.status != 0 {
			w.pass()
		}
		return
	}
	_ = w.gz.Close()
	w.gz.Reset(io.Discard) // lets go of the connection
	select {
	case gzipWriters <- w.gz:
	default:
	}
	w.gz = nil
}

func (w *gzipAnswer) Unwrap() http.ResponseWriter { return w.ResponseWriter }
