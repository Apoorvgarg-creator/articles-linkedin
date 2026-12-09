// fakedns is a tiny DNS server for the local demo only.
// It accepts RFC 2136 UPDATE messages for TXT records (what cert-manager's
// rfc2136 DNS01 solver sends) and answers SOA and TXT queries, so the
// cert-manager self-check passes. One zone, no auth, in memory.
package main

import (
	"flag"
	"log"
	"strings"
	"sync"

	"github.com/miekg/dns"
)

var (
	zone = flag.String("zone", "demo.test.", "the only zone this server owns")
	addr = flag.String("addr", "127.0.0.1:5353", "listen address (udp and tcp)")
	mu   sync.Mutex
	txt  = map[string]map[string]bool{} // fqdn -> set of TXT values
)

func handle(w dns.ResponseWriter, r *dns.Msg) {
	m := new(dns.Msg)
	m.SetReply(r)
	m.Authoritative = true
	if r.Opcode == dns.OpcodeUpdate {
		mu.Lock()
		for _, rr := range r.Ns {
			t, ok := rr.(*dns.TXT)
			if !ok {
				continue
			}
			name := strings.ToLower(t.Hdr.Name)
			val := strings.Join(t.Txt, "")
			switch t.Hdr.Class {
			case dns.ClassINET:
				if txt[name] == nil {
					txt[name] = map[string]bool{}
				}
				txt[name][val] = true
			default: // NONE or ANY = delete
				delete(txt[name], val)
			}
			log.Printf("update class=%d %s %q", t.Hdr.Class, name, val)
		}
		mu.Unlock()
		_ = w.WriteMsg(m)
		return
	}
	for _, q := range r.Question {
		name := strings.ToLower(q.Name)
		switch q.Qtype {
		case dns.TypeSOA:
			if name == *zone {
				soa, _ := dns.NewRR(*zone + " 60 IN SOA ns." + *zone + " admin." + *zone + " 1 60 60 60 60")
				m.Answer = append(m.Answer, soa)
			} else if !dns.IsSubDomain(*zone, name) {
				m.Rcode = dns.RcodeRefused
			} else {
				m.Rcode = dns.RcodeNameError
			}
		case dns.TypeTXT:
			mu.Lock()
			for v := range txt[name] {
				m.Answer = append(m.Answer, &dns.TXT{Hdr: dns.RR_Header{Name: q.Name, Rrtype: dns.TypeTXT, Class: dns.ClassINET, Ttl: 1}, Txt: []string{v}})
			}
			mu.Unlock()
		}
	}
	_ = w.WriteMsg(m)
}

func main() {
	flag.Parse()
	dns.HandleFunc(".", handle)
	for _, n := range []string{"udp", "tcp"} {
		// The default accept func answers NOTIMP to UPDATE messages, so accept everything.
		s := &dns.Server{Addr: *addr, Net: n, MsgAcceptFunc: func(dns.Header) dns.MsgAcceptAction { return dns.MsgAccept }}
		go func() { log.Fatal(s.ListenAndServe()) }()
	}
	log.Printf("fakedns listening on %s for %s", *addr, *zone)
	select {}
}
