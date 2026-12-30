package pf

import (
	"fmt"
	"sort"
	"strings"
)

// Translation priority bands. BSD/macOS PF evaluates translation rules (nat / no nat / rdr / no rdr)
// on a FIRST-MATCH-WINS basis, so per-device overrides MUST precede subnet-wide rules.
const (
	TranslationClientOverride = 10
	TranslationSubnetDefault  = 50
)

// Filter rule priority bands. BSD/macOS PF evaluates filter rules sequentially (with `quick`
// short-circuiting), so capabilities contribute filter rules into deterministic bands.
const (
	PriorityDHCP           = 10
	PriorityClientBlock    = 15
	PriorityLanAndCollab   = 20
	PriorityPortForward    = 25
	PriorityIPv6Policy     = 30
	PriorityICMP           = 40
	PriorityClientRoute    = 45
	PriorityInboundRoute   = 50
	PriorityTunnelPass     = 60
	PriorityCrossNicOut    = 70
	PriorityFailClosedDrop = 90
)

type macroEntry struct {
	name  string
	value string
}

type prioritizedEntry struct {
	priority int
	seq      int
	rule     string
}

// RuleBuilder composes memory-only PF sub-anchor rulesets while strictly enforcing
// BSD/macOS pf.conf grammar ordering:
//  1. Header comment
//  2. Macros
//  3. Traffic Normalization (scrub)
//  4. Translation (nat / no nat / rdr / no rdr, ordered by priority band)
//  5. Packet Filtering (pass / block, ordered by priority band)
type RuleBuilder struct {
	header       string
	macros       []macroEntry
	macroIndex   map[string]int
	scrubs       []string
	translations []prioritizedEntry
	filters      []prioritizedEntry
	nextSeq      int
}

func NewRuleBuilder(headerComment string) *RuleBuilder {
	return &RuleBuilder{
		header:     strings.TrimSpace(headerComment),
		macroIndex: make(map[string]int),
	}
}

func (b *RuleBuilder) SetMacro(name, value string) *RuleBuilder {
	if idx, exists := b.macroIndex[name]; exists {
		b.macros[idx].value = value
		return b
	}
	b.macroIndex[name] = len(b.macros)
	b.macros = append(b.macros, macroEntry{name: name, value: value})
	return b
}

func (b *RuleBuilder) AddScrub(rule string) *RuleBuilder {
	if r := strings.TrimSpace(rule); r != "" {
		b.scrubs = appendUnique(b.scrubs, r)
	}
	return b
}

func (b *RuleBuilder) AddTranslation(rule string) *RuleBuilder {
	return b.AddTranslationPriority(TranslationSubnetDefault, rule)
}

func (b *RuleBuilder) AddTranslationPriority(priority int, rule string) *RuleBuilder {
	for _, line := range strings.Split(rule, "\n") {
		r := strings.TrimSpace(line)
		if r == "" {
			continue
		}
		if hasPrioritizedRule(b.translations, r) {
			continue
		}
		b.nextSeq++
		b.translations = append(b.translations, prioritizedEntry{
			priority: priority,
			seq:      b.nextSeq,
			rule:     r,
		})
	}
	return b
}

func (b *RuleBuilder) AddFilter(priority int, rule string) *RuleBuilder {
	for _, line := range strings.Split(rule, "\n") {
		r := strings.TrimSpace(line)
		if r == "" {
			continue
		}
		if hasPrioritizedRule(b.filters, r) {
			continue
		}
		b.nextSeq++
		b.filters = append(b.filters, prioritizedEntry{
			priority: priority,
			seq:      b.nextSeq,
			rule:     r,
		})
	}
	return b
}

func (b *RuleBuilder) Build() string {
	var out strings.Builder
	if b.header != "" {
		if !strings.HasPrefix(b.header, "#") {
			out.WriteString("# ")
		}
		out.WriteString(b.header)
		out.WriteByte('\n')
	}

	if len(b.macros) > 0 {
		for _, m := range b.macros {
			fmt.Fprintf(&out, "%s = %q\n", m.name, m.value)
		}
		out.WriteByte('\n')
	}

	if len(b.scrubs) > 0 {
		for _, s := range b.scrubs {
			out.WriteString(s)
			out.WriteByte('\n')
		}
		out.WriteByte('\n')
	}

	if len(b.translations) > 0 {
		for _, tr := range sortEntries(b.translations) {
			out.WriteString(tr.rule)
			out.WriteByte('\n')
		}
		out.WriteByte('\n')
	}

	if len(b.filters) > 0 {
		for _, f := range sortEntries(b.filters) {
			out.WriteString(f.rule)
			out.WriteByte('\n')
		}
	}

	return out.String()
}

func sortEntries(items []prioritizedEntry) []prioritizedEntry {
	sorted := make([]prioritizedEntry, len(items))
	copy(sorted, items)
	sort.SliceStable(sorted, func(i, j int) bool {
		if sorted[i].priority != sorted[j].priority {
			return sorted[i].priority < sorted[j].priority
		}
		return sorted[i].seq < sorted[j].seq
	})
	return sorted
}

func hasPrioritizedRule(slice []prioritizedEntry, rule string) bool {
	for _, existing := range slice {
		if existing.rule == rule {
			return true
		}
	}
	return false
}

func appendUnique(slice []string, item string) []string {
	for _, s := range slice {
		if s == item {
			return slice
		}
	}
	return append(slice, item)
}
