// dnsprobe: starts a headscale binary on a throw-away directory, registers test nodes through the
// real control protocol (Noise / ts2021) and prints what the server tells those nodes about DNS.
//
//	dnsprobe [-keep] BIN SCENARIO.json
//	dnsprobe -batch DIR [-expected FILE | -record FILE] [-parallel N] [-report FILE] BIN
//
// The scenario format is described in README.txt next to this file. The batch mode runs every
// DIR/*.json scenario and either compares the results with a recorded file or records them.
package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"gopkg.in/yaml.v3"
	"tailscale.com/control/controlclient"
	"tailscale.com/net/netmon"
	"tailscale.com/net/tsdial"
	"tailscale.com/tailcfg"
	"tailscale.com/types/key"
)

const capVer = 106

type Step struct {
	Op       string `json:"op"`
	User     string `json:"user,omitempty"`
	Hostname string `json:"hostname,omitempty"`
	OS       string `json:"os,omitempty"`
	Node     int    `json:"node"`
	Name     string `json:"name,omitempty"`
	File     string `json:"file,omitempty"`
	Content  string `json:"content,omitempty"`
	SettleMS int    `json:"settle_ms,omitempty"`
	WaitMS   int    `json:"wait_ms,omitempty"`
}

type Scenario struct {
	Config     string            `json:"config"`      // YAML merged over the infrastructure settings
	RawConfig  string            `json:"raw_config"`  // if set, used verbatim instead of the generated file
	Files      map[string]string `json:"files"`       // files written into the working directory before start
	Env        map[string]string `json:"env"`         // extra environment for every headscale process
	Mode       string            `json:"mode"`        // "serve" (default) or "configtest"
	MaskSuffix bool              `json:"mask_suffix"` // print the random uniqueness suffix of node names as -XXXX
	Users      []string          `json:"users"`
	Steps      []Step            `json:"steps"`
}

type node struct {
	user     string
	hostname string
	os       string
	machine  key.MachinePrivate
	nodeKey  key.NodePrivate
	disco    key.DiscoPrivate
	nc       *controlclient.NoiseClient
	authed   bool
	last     string
}

type runner struct {
	bin      string
	dir      string
	cfg      string
	port     int
	grpc     int
	env      []string
	cmd      *exec.Cmd
	out      *lockedBuf
	done     chan struct{}
	nodes    []*node
	server   key.MachinePublic
	maskName bool
}

type lockedBuf struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (l *lockedBuf) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.b.Write(p)
}

func (l *lockedBuf) Bytes() []byte {
	l.mu.Lock()
	defer l.mu.Unlock()
	return append([]byte(nil), l.b.Bytes()...)
}

func freePort() int {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		panic(err)
	}
	defer l.Close()
	return l.Addr().(*net.TCPAddr).Port
}

func deepMerge(dst, src map[string]any) {
	for k, v := range src {
		if sm, ok := v.(map[string]any); ok {
			if dm, ok := dst[k].(map[string]any); ok {
				deepMerge(dm, sm)
				continue
			}
		}
		dst[k] = v
	}
}

func (r *runner) writeConfig(sc *Scenario) error {
	if sc.RawConfig != "" {
		return os.WriteFile(r.cfg, []byte(sc.RawConfig), 0o600)
	}
	infra := map[string]any{
		"server_url":                        fmt.Sprintf("http://127.0.0.1:%d", r.port),
		"listen_addr":                       fmt.Sprintf("127.0.0.1:%d", r.port),
		"metrics_listen_addr":               fmt.Sprintf("127.0.0.1:%d", freePort()),
		"grpc_listen_addr":                  fmt.Sprintf("127.0.0.1:%d", r.grpc),
		"grpc_allow_insecure":               true,
		"private_key_path":                  "private.key",
		"noise":                             map[string]any{"private_key_path": "noise_private.key"},
		"prefixes":                          map[string]any{"v4": "100.64.0.0/10", "v6": "fd7a:115c:a1e0::/48", "allocation": "sequential"},
		"derp":                              map[string]any{"server": map[string]any{"enabled": false}, "urls": []string{}, "paths": []string{"derp.yaml"}, "auto_update_enabled": false},
		"disable_check_updates":             true,
		"ephemeral_node_inactivity_timeout": "30m",
		"database":                          map[string]any{"type": "sqlite", "sqlite": map[string]any{"path": "db.sqlite"}},
		"unix_socket":                       "headscale.sock",
		"unix_socket_permission":            "0770",
		"log":                               map[string]any{"level": "info", "format": "json"},
		"policy":                            map[string]any{"mode": "file", "path": ""},
		"dns":                               map[string]any{"magic_dns": true, "base_domain": "tailnet.example", "nameservers": map[string]any{"global": []string{"1.1.1.1"}}},
		"logtail":                           map[string]any{"enabled": false},
	}
	var user map[string]any
	if strings.TrimSpace(sc.Config) != "" {
		if err := yaml.Unmarshal([]byte(sc.Config), &user); err != nil {
			return fmt.Errorf("scenario config: %w", err)
		}
	}
	// A scenario that sets dns: replaces the whole default dns block.
	if _, ok := user["dns"]; ok {
		delete(infra, "dns")
	}
	deepMerge(infra, user)
	b, err := yaml.Marshal(infra)
	if err != nil {
		return err
	}
	return os.WriteFile(r.cfg, b, 0o600)
}

var ansi = regexp.MustCompile(`\x1b\[[0-9;]*m`)

// wrapperRe matches the prefixes headscale puts in front of a configuration error; they are not compared.
var wrapperRe = regexp.MustCompile(`^(failed to load configuration while creating headscale instance|loading configuration|failed to load configuration): `)
var consoleErrRe = regexp.MustCompile(`error=("(?:[^"\\]|\\.)*"|\S+)`)
var consoleLvlRe = regexp.MustCompile(`\s(FTL|ERR|PNC)\s`)

func record(lvl, msg, e string) string {
	e = wrapperRe.ReplaceAllString(e, "")
	msg = strings.TrimSpace(msg)
	// a multi-line message (collected deprecation notices) comes out of a set in random order: sort its
	// lines before the level is attached, so the level always lands on the same line
	if strings.Contains(msg, "\n") {
		ml := strings.Split(msg, "\n")
		sort.Strings(ml)
		msg = strings.Join(ml, "\n")
	}
	s := lvl + ": " + msg
	if e != "" {
		s += " | " + e
	}
	// multi-line texts (collected deprecation notices) come out of a set: compare them sorted
	if strings.Contains(strings.TrimSpace(s), "\n") {
		ls := strings.Split(strings.TrimSpace(s), "\n")
		sort.Strings(ls)
		s = strings.Join(ls, " // ")
	}
	return s
}

// logSummary keeps the error and fatal log records: level, message and error text only (no times, no call
// sites, no wrapper prefixes); warnings and info are dropped.
func logSummary(raw []byte) []string {
	var out []string
	sc := bufio.NewScanner(bytes.NewReader(raw))
	sc.Buffer(make([]byte, 1<<20), 1<<20)
	for sc.Scan() {
		line := ansi.ReplaceAllString(strings.TrimSpace(sc.Text()), "")
		if line == "" {
			continue
		}
		if strings.HasPrefix(line, "{") {
			var m map[string]any
			if json.Unmarshal([]byte(line), &m) == nil {
				lvl, _ := m["level"].(string)
				if lvl == "fatal" || lvl == "error" || lvl == "panic" {
					msg, _ := m["message"].(string)
					e, _ := m["error"].(string)
					out = append(out, record(lvl, msg, e))
				}
				continue
			}
		}
		// console writer line: "2025-01-01T00:00:00Z FTL caller > message key=value"
		if loc := consoleLvlRe.FindStringSubmatchIndex(line); loc != nil {
			lvl := map[string]string{"FTL": "fatal", "ERR": "error", "PNC": "panic"}[line[loc[2]:loc[3]]]
			rest := line[loc[1]:]
			if j := strings.Index(rest, " > "); j >= 0 {
				rest = rest[j+3:]
			}
			e := ""
			if mm := consoleErrRe.FindStringSubmatch(rest); mm != nil {
				e = mm[1]
				if u, err := strconv.Unquote(e); err == nil {
					e = u
				}
				rest = strings.TrimSpace(strings.Replace(rest, mm[0], "", 1))
			}
			out = append(out, record(lvl, rest, e))
		}
	}
	return out
}

func (r *runner) command(args ...string) *exec.Cmd {
	cmd := exec.Command(r.bin, append([]string{"-c", r.cfg}, args...)...)
	cmd.Dir = r.dir
	cmd.Env = r.env
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	return cmd
}

func exitCode(err error) int {
	if err == nil {
		return 0
	}
	var ee *exec.ExitError
	if errors.As(err, &ee) {
		return ee.ExitCode()
	}
	return -1
}

func (r *runner) cli(args ...string) ([]byte, int) {
	var stdout bytes.Buffer
	cmd := r.command(args...)
	cmd.Stdout = &stdout
	err := cmd.Run()
	return stdout.Bytes(), exitCode(err)
}

func (r *runner) startServer() (ok bool, exit int, logs []string) {
	r.out = &lockedBuf{}
	r.done = make(chan struct{})
	r.cmd = r.command("serve")
	r.cmd.Stdout = r.out
	r.cmd.Stderr = r.out
	if err := r.cmd.Start(); err != nil {
		return false, -1, []string{"cannot start: " + err.Error()}
	}
	var werr error
	go func() { werr = r.cmd.Wait(); close(r.done) }()
	deadline := time.Now().Add(40 * time.Second)
	for time.Now().Before(deadline) {
		select {
		case <-r.done:
			return false, exitCode(werr), logSummary(r.out.Bytes())
		default:
		}
		resp, err := http.Get(fmt.Sprintf("http://127.0.0.1:%d/health", r.port))
		if err == nil {
			resp.Body.Close()
			if resp.StatusCode == 200 {
				return true, 0, nil
			}
		}
		time.Sleep(100 * time.Millisecond)
	}
	r.stop()
	return false, -2, append(logSummary(r.out.Bytes()), "timeout waiting for server")
}

func (r *runner) stop() {
	if r.cmd == nil || r.cmd.Process == nil {
		return
	}
	syscall.Kill(-r.cmd.Process.Pid, syscall.SIGKILL)
	select {
	case <-r.done:
	case <-time.After(5 * time.Second):
	}
}

func (r *runner) serverKey() (key.MachinePublic, error) {
	resp, err := http.Get(fmt.Sprintf("http://127.0.0.1:%d/key?v=%d", r.port, capVer))
	if err != nil {
		return key.MachinePublic{}, err
	}
	defer resp.Body.Close()
	var k tailcfg.OverTLSPublicKeyResponse
	if err := json.NewDecoder(resp.Body).Decode(&k); err != nil {
		return key.MachinePublic{}, err
	}
	return k.PublicKey, nil
}

func (r *runner) userID(name string) string {
	out, code := r.cli("users", "list", "-o", "json")
	if code != 0 {
		return ""
	}
	var us []map[string]any
	if json.Unmarshal(out, &us) != nil {
		return ""
	}
	for _, u := range us {
		if n, _ := u["name"].(string); n == name {
			switch id := u["id"].(type) {
			case float64:
				return strconv.FormatInt(int64(id), 10)
			case string:
				return id
			}
		}
	}
	return ""
}

// authKey creates a pre-auth key; the --user flag takes a name in older releases and an id in newer ones.
func (r *runner) authKey(user string) (string, string) {
	out, code := r.cli("preauthkeys", "create", "--user", user, "--expiration", "1h", "-o", "json")
	if code != 0 {
		if id := r.userID(user); id != "" {
			out, code = r.cli("preauthkeys", "create", "--user", id, "--expiration", "1h", "-o", "json")
		}
	}
	if code != 0 {
		return "", "preauthkeys create failed"
	}
	var m map[string]any
	if json.Unmarshal(out, &m) != nil {
		return "", "preauthkeys output not json"
	}
	k, _ := m["key"].(string)
	return k, ""
}

func (n *node) client(r *runner) error {
	if n.nc != nil {
		return nil
	}
	nc, err := controlclient.NewNoiseClient(controlclient.NoiseOpts{
		PrivKey:      n.machine,
		ServerPubKey: r.server,
		ServerURL:    fmt.Sprintf("http://127.0.0.1:%d", r.port),
		Dialer:       tsdial.NewDialer(netmon.NewStatic()),
		Logf:         func(string, ...any) {},
	})
	if err != nil {
		return err
	}
	n.nc = nc
	return nil
}

func hostinfo(n *node) *tailcfg.Hostinfo {
	return &tailcfg.Hostinfo{
		IPNVersion:   "1.76.0",
		Hostname:     n.hostname,
		OS:           n.os,
		OSVersion:    "1",
		BackendLogID: "probe",
	}
}

func (r *runner) post(n *node, path string, body any, timeout time.Duration) (*http.Response, context.CancelFunc, error) {
	if err := n.client(r); err != nil {
		return nil, nil, err
	}
	b, _ := json.Marshal(body)
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	hr, _ := http.NewRequestWithContext(ctx, "POST", fmt.Sprintf("http://127.0.0.1:%d%s", r.port, path), bytes.NewReader(b))
	resp, err := n.nc.Client.Do(hr)
	if err != nil {
		cancel()
		return nil, nil, err
	}
	return resp, cancel, nil
}

func (r *runner) register(n *node, authKey string) (map[string]any, error) {
	resp, cancel, err := r.post(n, "/machine/register", tailcfg.RegisterRequest{
		Version:  capVer,
		NodeKey:  n.nodeKey.Public(),
		Auth:     &tailcfg.RegisterResponseAuth{AuthKey: authKey},
		Hostinfo: hostinfo(n),
	}, 20*time.Second)
	if err != nil {
		return nil, err
	}
	defer cancel()
	defer resp.Body.Close()
	body, _ := io.ReadAll(resp.Body)
	// Only the outcome is compared, not the wording of a refusal.
	res := map[string]any{"accepted": false}
	if resp.StatusCode != 200 {
		return res, nil
	}
	var rr tailcfg.RegisterResponse
	if err := json.Unmarshal(body, &rr); err != nil {
		return res, nil
	}
	res["accepted"] = rr.MachineAuthorized && rr.Error == ""
	return res, nil
}

// mapFull asks for a streaming map and returns the first (full) response.
func (r *runner) mapFull(n *node) (*tailcfg.MapResponse, error) {
	resp, cancel, err := r.post(n, "/machine/map", tailcfg.MapRequest{
		Version:  capVer,
		NodeKey:  n.nodeKey.Public(),
		DiscoKey: n.disco.Public(),
		Stream:   true,
		Hostinfo: hostinfo(n),
	}, 20*time.Second)
	if err != nil {
		return nil, err
	}
	defer cancel()
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return nil, fmt.Errorf("map: http %d", resp.StatusCode)
	}
	for {
		var lenb [4]byte
		if _, err := io.ReadFull(resp.Body, lenb[:]); err != nil {
			return nil, err
		}
		buf := make([]byte, binary.LittleEndian.Uint32(lenb[:]))
		if _, err := io.ReadFull(resp.Body, buf); err != nil {
			return nil, err
		}
		var mr tailcfg.MapResponse
		if err := json.Unmarshal(buf, &mr); err != nil {
			return nil, err
		}
		if mr.KeepAlive {
			continue
		}
		return &mr, nil
	}
}

// mapUpdate sends a non-streaming hostinfo update, as a client does when its hostname changes.
func (r *runner) mapUpdate(n *node) error {
	resp, cancel, err := r.post(n, "/machine/map", tailcfg.MapRequest{
		Version:   capVer,
		NodeKey:   n.nodeKey.Public(),
		DiscoKey:  n.disco.Public(),
		Stream:    false,
		OmitPeers: true,
		Hostinfo:  hostinfo(n),
	}, 20*time.Second)
	if err != nil {
		return err
	}
	defer cancel()
	defer resp.Body.Close()
	io.Copy(io.Discard, resp.Body)
	if resp.StatusCode != 200 {
		return fmt.Errorf("map update: http %d", resp.StatusCode)
	}
	return nil
}

func sortedRecords(recs []tailcfg.DNSRecord) []tailcfg.DNSRecord {
	out := append([]tailcfg.DNSRecord(nil), recs...)
	sort.Slice(out, func(i, j int) bool {
		a, b := out[i], out[j]
		if a.Name != b.Name {
			return a.Name < b.Name
		}
		if a.Type != b.Type {
			return a.Type < b.Type
		}
		return a.Value < b.Value
	})
	return out
}

var suffixRe = regexp.MustCompile(`^(.+)-[a-z0-9]{8}(\..*)?$`)

func (r *runner) mask(s string) string {
	if !r.maskName {
		return s
	}
	return suffixRe.ReplaceAllString(s, "$1-XXXX$2")
}

// project keeps only what is about DNS: the control domain, the DNS config and the names of the nodes.
func (r *runner) project(mr *tailcfg.MapResponse) map[string]any {
	res := map[string]any{"Domain": mr.Domain}
	if mr.DNSConfig != nil {
		d := *mr.DNSConfig
		d.ExtraRecords = sortedRecords(d.ExtraRecords)
		routes := d.Routes
		d.Routes = nil
		b, _ := json.Marshal(d)
		var generic map[string]any
		json.Unmarshal(b, &generic)
		// Reverse-DNS zones of the tailnet address ranges are summarised (count and a short digest);
		// every other route is printed in full.
		other := map[string]any{}
		var rev []string
		for name, rs := range routes {
			if (strings.HasSuffix(name, ".in-addr.arpa") || strings.HasSuffix(name, ".ip6.arpa")) && len(rs) == 0 {
				rev = append(rev, name)
				continue
			}
			other[name] = rs
		}
		sort.Strings(rev)
		if len(other) > 0 {
			generic["Routes"] = other
		}
		if len(rev) > 0 {
			h := sha256.Sum256([]byte(strings.Join(rev, "\n")))
			generic["ReverseZones"] = map[string]any{"count": len(rev), "sha256_8": hex.EncodeToString(h[:4])}
		}
		res["DNSConfig"] = generic
	} else {
		res["DNSConfig"] = nil
	}
	if mr.Node != nil {
		res["SelfName"] = r.mask(mr.Node.Name)
	}
	var peers []string
	for _, p := range mr.Peers {
		peers = append(peers, r.mask(p.Name))
	}
	sort.Strings(peers)
	res["Peers"] = peers
	return res
}

func (r *runner) nodeRows() []map[string]any {
	out, code := r.cli("nodes", "list", "-o", "json")
	if code != 0 {
		return nil
	}
	var ns []map[string]any
	if json.Unmarshal(out, &ns) != nil {
		return nil
	}
	sort.Slice(ns, func(i, j int) bool {
		a, _ := ns[i]["id"].(float64)
		b, _ := ns[j]["id"].(float64)
		return a < b
	})
	return ns
}

func (r *runner) nodesList() any {
	ns := r.nodeRows()
	if ns == nil {
		return map[string]any{"error": "nodes list failed"}
	}
	var res []any
	for _, n := range ns {
		u, _ := n["user"].(map[string]any)
		un, _ := u["name"].(string)
		gn := n["given_name"]
		if s, ok := gn.(string); ok {
			gn = r.mask(s)
		}
		res = append(res, map[string]any{"name": n["name"], "given_name": gn, "user": un})
	}
	return res
}

func (r *runner) nodeID(idx int) string {
	ns := r.nodeRows()
	if idx < 0 || idx >= len(ns) {
		return ""
	}
	id, _ := ns[idx]["id"].(float64)
	return strconv.FormatInt(int64(id), 10)
}

func runScenario(bin string, sc *Scenario, keep bool) map[string]any {
	result := map[string]any{}
	dir, err := os.MkdirTemp("", "dnsprobe")
	if err != nil {
		return map[string]any{"probe_error": err.Error()}
	}
	if !keep {
		defer os.RemoveAll(dir)
	} else {
		fmt.Fprintln(os.Stderr, "working directory:", dir)
	}
	r := &runner{bin: bin, dir: dir, cfg: filepath.Join(dir, "config.yaml"), port: freePort(), grpc: freePort(), maskName: sc.MaskSuffix}
	r.env = []string{"PATH=" + os.Getenv("PATH"), "HOME=" + dir, "TZ=UTC", "NO_COLOR=1"}
	for k, v := range sc.Env {
		r.env = append(r.env, k+"="+v)
	}
	os.WriteFile(filepath.Join(dir, "derp.yaml"), []byte("regions:\n  900:\n    regionid: 900\n    regioncode: test\n    regionname: Test\n    nodes:\n      - name: 900a\n        regionid: 900\n        hostname: derp.test.invalid\n        ipv4: 192.0.2.1\n        stunport: -1\n        stunonly: false\n        derpport: 443\n"), 0o600)
	for name, content := range sc.Files {
		p := filepath.Join(dir, name)
		os.MkdirAll(filepath.Dir(p), 0o755)
		os.WriteFile(p, []byte(content), 0o600)
	}
	if err := r.writeConfig(sc); err != nil {
		return map[string]any{"probe_error": err.Error()}
	}

	if sc.Mode == "configtest" {
		var out bytes.Buffer
		cmd := r.command("configtest")
		cmd.Stdout, cmd.Stderr = &out, &out
		err := cmd.Run()
		result["exit"] = exitCode(err)
		result["logs"] = logSummary(out.Bytes())
		return result
	}

	ok, code, logs := r.startServer()
	for try := 0; try < 4 && !ok && strings.Contains(strings.Join(logs, " "), "address already in use"); try++ {
		r.port, r.grpc = freePort(), freePort()
		r.writeConfig(sc)
		ok, code, logs = r.startServer()
	}
	result["start"] = map[string]any{"ok": ok, "exit": code, "logs": logs}
	if !ok {
		return result
	}
	defer r.stop()
	if r.server, err = r.serverKey(); err != nil {
		result["probe_error"] = "server key: " + err.Error()
		return result
	}
	for _, u := range sc.Users {
		c := 1
		for try := 0; try < 5 && c != 0; try++ {
			_, c = r.cli("users", "create", u)
			if c != 0 {
				time.Sleep(200 * time.Millisecond)
			}
		}
	}

	var steps []any
	for i, st := range sc.Steps {
		entry := map[string]any{"i": i, "op": st.Op}
		switch st.Op {
		case "register":
			n := &node{user: st.User, hostname: st.Hostname, os: st.OS, machine: key.NewMachine(), nodeKey: key.NewNode(), disco: key.NewDisco()}
			if n.os == "" {
				n.os = "linux"
			}
			r.nodes = append(r.nodes, n)
			ak, e := r.authKey(st.User)
			if e != "" {
				entry["error"] = e
				break
			}
			res, err := r.register(n, ak)
			if err != nil {
				entry["error"] = "register request failed"
				break
			}
			entry["result"] = res
			if a, _ := res["accepted"].(bool); a {
				n.authed = true
				// like a real client, report host information right after registering
				if err := r.mapUpdate(n); err != nil {
					entry["update_error"] = true
				}
			}
		case "map":
			if st.Node >= len(r.nodes) || !r.nodes[st.Node].authed {
				entry["error"] = "node not registered"
				break
			}
			n := r.nodes[st.Node]
			if st.SettleMS > 0 {
				time.Sleep(time.Duration(st.SettleMS) * time.Millisecond)
			}
			deadline := time.Now().Add(time.Duration(st.WaitMS) * time.Millisecond)
			for {
				mr, err := r.mapFull(n)
				if err != nil {
					entry["error"] = "map request failed"
					break
				}
				p := r.project(mr)
				pb, _ := json.Marshal(p)
				if st.WaitMS > 0 && string(pb) == n.last && time.Now().Before(deadline) {
					time.Sleep(250 * time.Millisecond)
					continue
				}
				n.last = string(pb)
				entry["map"] = p
				break
			}
		case "hostname":
			if st.Node >= len(r.nodes) || !r.nodes[st.Node].authed {
				entry["error"] = "node not registered"
				break
			}
			n := r.nodes[st.Node]
			n.hostname = st.Hostname
			if err := r.mapUpdate(n); err != nil {
				entry["error"] = "update failed"
			}
		case "rename":
			id := r.nodeID(st.Node)
			_, c := r.cli("nodes", "rename", "-i", id, st.Name)
			entry["exit"] = c
		case "write":
			p := filepath.Join(dir, st.File)
			os.MkdirAll(filepath.Dir(p), 0o755)
			if err := os.WriteFile(p, []byte(st.Content), 0o600); err != nil {
				entry["error"] = "write failed"
			}
		case "reregister":
			if st.Node >= len(r.nodes) || !r.nodes[st.Node].authed {
				entry["error"] = "node not registered"
				break
			}
			n := r.nodes[st.Node]
			if st.Hostname != "" {
				n.hostname = st.Hostname
			}
			ak, e := r.authKey(n.user)
			if e != "" {
				entry["error"] = e
				break
			}
			res, err := r.register(n, ak)
			if err != nil {
				entry["error"] = "register request failed"
				break
			}
			entry["result"] = res
			if a, _ := res["accepted"].(bool); a {
				if err := r.mapUpdate(n); err != nil {
					entry["update_error"] = true
				}
			}
		case "replace":
			p := filepath.Join(dir, st.File)
			os.MkdirAll(filepath.Dir(p), 0o755)
			tmp := p + ".swap"
			if err := os.WriteFile(tmp, []byte(st.Content), 0o600); err != nil {
				entry["error"] = "write failed"
				break
			}
			if err := os.Rename(tmp, p); err != nil {
				entry["error"] = "rename failed"
			}
		case "remove":
			if err := os.Remove(filepath.Join(dir, st.File)); err != nil {
				entry["error"] = "remove failed"
			}
		case "list":
			entry["nodes"] = r.nodesList()
		case "sleep":
			time.Sleep(time.Duration(st.WaitMS) * time.Millisecond)
		default:
			entry["error"] = "unknown op"
		}
		steps = append(steps, entry)
	}
	result["steps"] = steps
	if os.Getenv("DNSPROBE_DEBUG") != "" {
		if lg := logSummary(r.out.Bytes()); len(lg) > 0 {
			result["server_errors"] = lg
		}
	}
	return result
}

// normalise round-trips through JSON so results can be compared structurally.
func normalise(v map[string]any) map[string]any {
	b, _ := json.Marshal(v)
	var out map[string]any
	json.Unmarshal(b, &out)
	return out
}

func loadScenario(path string) (*Scenario, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var sc Scenario
	if err := json.Unmarshal(raw, &sc); err != nil {
		return nil, err
	}
	return &sc, nil
}

func batch(dir, expectedPath, recordPath, reportPath, bin string, parallel, retries int) int {
	files, _ := filepath.Glob(filepath.Join(dir, "*.json"))
	sort.Strings(files)
	var expected map[string]map[string]any
	if expectedPath != "" {
		raw, err := os.ReadFile(expectedPath)
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			return 2
		}
		if err := json.Unmarshal(raw, &expected); err != nil {
			fmt.Fprintln(os.Stderr, err)
			return 2
		}
	}
	type res struct {
		id   string
		got  map[string]any
		pass bool
	}
	results := make([]res, len(files))
	var wg sync.WaitGroup
	sem := make(chan struct{}, parallel)
	for i, f := range files {
		wg.Add(1)
		go func(i int, f string) {
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()
			id := strings.TrimSuffix(filepath.Base(f), ".json")
			sc, err := loadScenario(f)
			if err != nil {
				results[i] = res{id, map[string]any{"probe_error": err.Error()}, false}
				return
			}
			var got map[string]any
			pass := false
			for attempt := 0; attempt <= retries; attempt++ {
				got = normalise(runScenario(bin, sc, false))
				if expected == nil {
					pass = true
					break
				}
				if reflect.DeepEqual(got, expected[id]) {
					pass = true
					break
				}
			}
			results[i] = res{id, got, pass}
		}(i, f)
	}
	wg.Wait()
	rec := map[string]map[string]any{}
	failed := []string{}
	diffs := map[string]any{}
	for _, r := range results {
		rec[r.id] = r.got
		if !r.pass {
			failed = append(failed, r.id)
			if len(diffs) < 12 {
				diffs[r.id] = map[string]any{"expected": expected[r.id], "got": r.got}
			}
		}
	}
	if recordPath != "" {
		b, _ := json.MarshalIndent(rec, "", " ")
		os.WriteFile(recordPath, b, 0o644)
	}
	if reportPath != "" {
		rep := map[string]any{"total": len(results), "passed": len(results) - len(failed), "failed": failed, "first_diffs": diffs}
		b, _ := json.MarshalIndent(rep, "", " ")
		os.WriteFile(reportPath, b, 0o644)
	}
	fmt.Printf("scenarios: %d, matched: %d, differ: %d\n", len(results), len(results)-len(failed), len(failed))
	if len(failed) > 0 {
		n := len(failed)
		if n > 40 {
			n = 40
		}
		fmt.Println("first failing:", strings.Join(failed[:n], " "))
		return 1
	}
	return 0
}

func main() {
	keep := flag.Bool("keep", false, "keep the working directory (single scenario mode)")
	batchDir := flag.String("batch", "", "run every *.json scenario in this directory")
	expected := flag.String("expected", "", "batch: compare with this recorded results file")
	recordTo := flag.String("record", "", "batch: write the results to this file")
	report := flag.String("report", "", "batch: write a JSON report")
	parallel := flag.Int("parallel", 3, "batch: scenarios run at the same time")
	retries := flag.Int("retries", 1, "batch: repeat a scenario that does not match this many times")
	flag.Parse()

	if *batchDir != "" {
		if flag.NArg() != 1 {
			fmt.Fprintln(os.Stderr, "usage: dnsprobe -batch DIR [-expected FILE | -record FILE] BIN")
			os.Exit(2)
		}
		bin, _ := filepath.Abs(flag.Arg(0))
		os.Exit(batch(*batchDir, *expected, *recordTo, *report, bin, *parallel, *retries))
	}
	if flag.NArg() != 2 {
		fmt.Fprintln(os.Stderr, "usage: dnsprobe [-keep] BIN SCENARIO.json")
		os.Exit(2)
	}
	bin, _ := filepath.Abs(flag.Arg(0))
	sc, err := loadScenario(flag.Arg(1))
	if err != nil {
		fmt.Fprintln(os.Stderr, "scenario:", err)
		os.Exit(2)
	}
	go func() { time.Sleep(4 * time.Minute); fmt.Fprintln(os.Stderr, "probe: overall timeout"); os.Exit(3) }()
	b, _ := json.MarshalIndent(normalise(runScenario(bin, sc, *keep)), "", "  ")
	fmt.Println(string(b))
}
