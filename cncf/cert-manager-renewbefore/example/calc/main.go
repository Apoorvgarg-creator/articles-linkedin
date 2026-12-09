// calc calls cert-manager's own pki.RenewalTime (v1.21.3) for the same
// lifetimes and settings as the cluster demo, so you can check the math
// without a cluster. Lifetimes are "N days minus 1 second", like the
// local ACME server (Pebble) issues them.
package main

import (
	"fmt"
	"time"

	"github.com/cert-manager/cert-manager/pkg/util/pki"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

func main() {
	day := 24 * time.Hour
	lifetimes := []struct {
		name string
		d    time.Duration
	}{{"90d", 90 * day}, {"64d", 64 * day}, {"45d", 45 * day}, {"160h", 160 * time.Hour}}
	pct := int32(33)
	settings := []struct {
		name string
		rb   *metav1.Duration
		pct  *int32
	}{
		{"(none)", nil, nil},
		{"720h", &metav1.Duration{Duration: 720 * time.Hour}, nil},
		{"1440h", &metav1.Duration{Duration: 1440 * time.Hour}, nil},
		{"33%", nil, &pct},
	}
	notBefore := time.Date(2027, 3, 1, 0, 0, 0, 0, time.UTC)
	fmt.Printf("%-6s %-7s %10s %14s %10s\n", "life", "setting", "renews at", "before expiry", "% of life")
	for _, l := range lifetimes {
		notAfter := notBefore.Add(l.d - time.Second)
		for _, s := range settings {
			rt, err := pki.RenewalTime(notBefore, notAfter, s.rb, s.pct, nil)
			if err != nil {
				panic(err)
			}
			after := rt.Sub(notBefore)
			fmt.Printf("%-6s %-7s %9.2fd %13.2fd %9.1f%%\n", l.name, s.name,
				after.Hours()/24, notAfter.Sub(rt.Time).Hours()/24, 100*float64(after)/float64(notAfter.Sub(notBefore)))
		}
	}
}
