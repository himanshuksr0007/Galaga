pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs

// dev: git repos for the launcher's dev mode, and the focused window's repo
// for the bar's git piece (juanillo's, with his never-run-repo-commands
// guards kept and widened). Off unless settings -> features turns it on:
// no scan, no probing, the piece and the launcher mode do not exist.
//  - repos: find under ~ (depth 4), newest first, rescanned at most once a
//    minute and only when dev mode opens
//  - the focused repo: any window; what it is comes from its .desktop
//    categories, not an app list. Terminal -> the cwd of its newest pty;
//    browser -> never (a page title is not a project); JetBrains -> the
//    project name in the title, mapped through recentProjects.xml; the
//    rest -> a path in the title, a known repo name in the title, and for
//    single-window processes their integrated terminal, argv files and cwd.
//    No repo -- the piece hides
//  - safety: git obeys the repo's .git/config, which can name programs to
//    run (a stranger's zip with its .git). Every automatic call carries
//    safeEnv, and status is skipped when the repo defines its own filters
//    (services/dev-status.sh). The clicked actions are held to the same
//    line: fetch runs with repo commands overridden, gh is asked about
//    owner/repo from home instead of running inside the repo, and the
//    editor is one resolved command run by argv, never through a shell
//  - ci: the last gh run for the branch, only while the card is open,
//    cached 90 s, only when gh exists and the remote is github
// watch -- the piece is in a visible bar (the shell aggregates); active --
// a card is open. Probes are sequenced by generation and every stage runs
// under timeout, so a hung repo cannot wedge the piece and a stale result
// cannot land over a newer focus
Singleton {
    id: root

    readonly property bool on: Theme.state.featDev
    property bool watch: false
    property bool active: false
    readonly property string home: Quickshell.env("HOME")

    // the editor, resolved in one place: the features-page pick, else the
    // first installed of the usual ones, else "" -- the terminal alone.
    // A pick is a bare command name; anything with shell in it is refused
    readonly property string editor: {
        const pick = Theme.state.devEditor;
        if (pick === "terminal") return "";
        if (pick) return /^[A-Za-z0-9._-]+$/.test(pick) ? pick : "";
        for (const [id, cmd] of [["code", "code"], ["com.visualstudio.code", "code"],
                ["code-oss", "code-oss"], ["codium", "codium"], ["com.vscodium.codium", "codium"],
                ["cursor", "cursor"], ["zed", "zed"], ["dev.zed.Zed", "zed"]])
            if (DesktopEntries.byId(id)) return cmd;
        return "";
    }

    // ---------------------------------------------------------------- repos
    property var repos: [] // [{ path, name, mtime }]
    property real scanAt: 0
    // last opened first, then newest -- the launcher's order
    readonly property var reposSorted: repos.slice().sort((a, b) =>
        (b.path === Theme.state.devLast) - (a.path === Theme.state.devLast) || b.mtime - a.mtime)

    function scan(force) {
        if (!on || findP.running || (!force && Date.now() - scanAt < 60000)) return;
        scanAt = Date.now();
        // .git may be a file (worktrees, submodules); toolchains and caches pruned
        findP.exec(["timeout", "10", "sh", "-c",
            "find \"$HOME\" -maxdepth 4 \\( -name node_modules -o -name .cache -o -name .cargo -o -name .rustup -o -name .npm -o -name .var -o -name .steam -o -name .wine -o -name target -o -name site-packages -o -path \"$HOME/workspace/tools\" \\) -prune -o -name .git \\( -type d -o -type f \\) -printf '%T@ %h\\n' 2>/dev/null"]);
    }
    Process {
        id: findP
        stdout: StdioCollector {
            onStreamFinished: {
                const seen = new Set();
                root.repos = text.split("\n").map(l => {
                    const i = l.indexOf(" ");
                    return i < 0 ? null : { mtime: parseFloat(l.slice(0, i)), path: l.slice(i + 1) };
                }).filter(r => r && !seen.has(r.path) && seen.add(r.path))
                    .map(r => Object.assign(r, { name: r.path.split("/").pop() }))
                    .sort((a, b) => b.mtime - a.mtime).slice(0, 200);
            }
        }
    }

    function open(path) {
        Theme.state.devLast = path;
        if (editor) Quickshell.execDetached({ command: [editor, path], workingDirectory: path });
        else terminal(path);
        probe();
    }
    function terminal(path) { Quickshell.execDetached({ command: ["kitty", "--directory", path], workingDirectory: path }); }

    // ------------------------------------------------------------ the repo in focus
    property string repo: "" // the repo root; empty -- none in focus
    readonly property string name: repo.split("/").pop()
    property string branch: ""
    property string upstream: ""
    property int ahead: 0
    property int behind: 0
    property int staged: 0
    property int modified: 0
    property int untracked: 0
    property int conflicts: 0
    property int stash: 0
    property string subject: ""
    property string when: ""
    property string ghRepo: "" // owner/repo when the remote is github, else ""
    readonly property int changes: staged + modified + untracked + conflicts
    readonly property bool dirty: changes > 0
    property bool guarded: false // the repo defines its own filters: branch only, changes not counted
    // nothing the repo configures may run: no fsmonitor, no hooks, no pager,
    // no signature check (gpg.program), no lazy fetch from a partial clone
    // (core.sshCommand, uploadpack), no ext:: transport, no credential
    // helper, no submodule summary diff
    readonly property var safeEnv: ({
        GIT_CONFIG_COUNT: "7",
        GIT_CONFIG_KEY_0: "core.fsmonitor", GIT_CONFIG_VALUE_0: "false",
        GIT_CONFIG_KEY_1: "log.showSignature", GIT_CONFIG_VALUE_1: "false",
        GIT_CONFIG_KEY_2: "core.hooksPath", GIT_CONFIG_VALUE_2: "/dev/null",
        GIT_CONFIG_KEY_3: "core.pager", GIT_CONFIG_VALUE_3: "cat",
        GIT_CONFIG_KEY_4: "protocol.ext.allow", GIT_CONFIG_VALUE_4: "never",
        GIT_CONFIG_KEY_5: "credential.helper", GIT_CONFIG_VALUE_5: "",
        GIT_CONFIG_KEY_6: "status.submoduleSummary", GIT_CONFIG_VALUE_6: "false",
        GIT_NO_LAZY_FETCH: "1", GIT_OPTIONAL_LOCKS: "0", GIT_TERMINAL_PROMPT: "0"
    })

    // ci: "" no data, "ok", "fail", "run", "other"
    property string ci: ""
    property string ciName: ""
    property var ciAt: ({})

    // the .desktop entries load late: without them a browser cannot be told apart
    readonly property int apps: DesktopEntries.applications.values.length
    Timer { id: again; interval: 300; onTriggered: root.probe() }

    property int gen: 0
    property bool probeDirty: false
    readonly property bool probing: winP.running || ideP.running || cwdP.running || gitP.running
    function probe() {
        if (!on || !watch && !active) return;
        if (probing) { probeDirty = true; return; }
        gen++;
        winP.myGen = gen;
        winP.exec(["timeout", "4", "hyprctl", "-j", "activewindow"]);
    }
    function stageDone(myGen) {
        // a newer focus asked while this chain ran: drop the stale result
        // and probe the window that is actually in focus now
        if (probeDirty) { probeDirty = false; Qt.callLater(root.probe); return true; }
        return myGen !== gen;
    }
    onActiveChanged: if (active) { probe(); ciCheck(); }
    onOnChanged: if (!on) { clear(); repos = []; }
    Timer {
        running: root.on && root.watch
        interval: Theme.perfLite ? 15000 : 5000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.probe()
    }

    Process {
        id: winP
        property int myGen: 0
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.stageDone(winP.myGen)) return;
                let w = null;
                try { w = JSON.parse(text); } catch (e) {}
                const cls = String(w?.class ?? ""), title = String(w?.title ?? ""), pid = w?.pid ?? 0;
                if (!(pid > 0)) return root.clear();
                if (/^jetbrains-/i.test(cls)) {
                    root.ideTitle = title;
                    ideP.myGen = winP.myGen;
                    // newest config first: several IDE versions (and their -backup) may exist
                    return ideP.exec(["timeout", "4", "sh", "-c", "ls -t \"$HOME\"/.config/Google/*/options/recentProjects.xml \"$HOME\"/.config/JetBrains/*/options/recent*.xml 2>/dev/null | while IFS= read -r f; do cat \"$f\"; done"]);
                }
                if (!root.apps) { again.restart(); return root.clear(); }
                const cats = Array.from(DesktopEntries.heuristicLookup(cls)?.categories ?? []);
                if (cats.includes("WebBrowser")) return root.clear();
                const term = cats.includes("TerminalEmulator") || /kitty|alacritty|foot|wezterm|ghostty|konsole|terminal|xterm|terminator|tilix|^st$/i.test(cls);
                // a terminal's title does not count: it may be a command's ("yay") or another machine's path (ssh)
                const hit = term ? "" : root.titleRepo(title);
                cwdP.myGen = winP.myGen;
                cwdP.exec(["timeout", "4", "bash", "-c", root.findRepo, "_", String(pid), term ? "1" : "", hit,
                    ...(term ? [] : root.titlePaths(title))]);
            }
        }
    }
    Process {
        id: cwdP
        property int myGen: 0
        environment: root.safeEnv
        stdout: StdioCollector { onStreamFinished: { if (!root.stageDone(cwdP.myGen)) root.gitAt(text.trim(), cwdP.myGen); } }
    }

    // paths (/... or ~/...) a title may carry, longest first: they may hold
    // spaces with text behind them. Capped, home only, never the kernel
    // filesystems -- a title is other people's text
    function titlePaths(title) {
        const out = [];
        const re = /(^|[\s(\[«"'])(?=~?\/[^\s\/])/g;
        for (let m; (m = re.exec(title)) && out.length < 24;) {
            let p = title.slice(m.index + m[1].length).replace(/^~/, home);
            for (; p && out.length < 24; p = /\s/.test(p) ? p.replace(/\s+\S*$/, "") : "") {
                if (p.length <= 512 && (p === home || p.startsWith(home + "/"))) out.push(p);
                const bare = p.replace(/[)\]»"',:;]+$/, "");
                if (bare !== p && bare.length <= 512 && bare.startsWith(home + "/")) out.push(bare);
            }
            if (!m[0]) re.lastIndex++;
        }
        return out;
    }
    // "file - folder - Code", "folder — file", "folder - Thunar": one piece of the title is a known repo
    function titleRepo(title) {
        const parts = title.split(/\s+[-–—|•·]\s+/).map(x => x.trim());
        const hit = repos.find(r => parts.includes(r.name));
        if (!hit && Date.now() - scanAt > 300000) scan(true);
        return hit ? hit.path : "";
    }
    // $1 pid, $2 is a terminal, $3 repo by name, $4... title paths -> prints the repo folder, or nothing
    readonly property string findRepo: `
        pid=$1 term=$2 named=$3; shift 3
        top() { local d=$1; case $d in /proc|/proc/*|/sys|/sys/*|/dev|/dev/*) return 1 ;; esac; [ -d "$d" ] || d=$(dirname -- "$d"); git -C "$d" rev-parse --show-toplevel 2>/dev/null; }
        for p in "$@"; do [ -e "$p" ] && { top "$p"; exit; }; done
        [ "$named" ] && { echo "$named"; exit; }
        [ "$term" ] || [ "$(hyprctl -j clients | grep -cE '"pid": *'"$pid,")" -le 1 ] || exit
        # the newest pty in the tree that is not the window's own (launched from another terminal)
        # and not nested in another (background jobs with their own pty); kitten is kitty's helper
        for p in $(ps -eo pid=,ppid=,tty=,comm= | awk -v r="$pid" '
            { par[$1] = $2; tty[$1] = $3; com[$1] = $4; id[NR] = $1 }
            END {
                for (i = NR; i > 0; i--) {
                    p = id[i]; if (p == r || tty[p] == "?" || tty[p] == tty[r] || com[p] == "kitten") continue
                    for (q = p; q in par && q != r && q > 1; q = par[q])
                        if (tty[q] != "?" && tty[q] != tty[r] && tty[q] != tty[p]) break
                    if (q != r) continue
                    if (t == "") t = tty[p]
                    if (tty[p] == t) print p
                }
            }'); do
            d=$(readlink "/proc/$p/cwd") && top "$d" && exit
        done
        [ "$term" ] && exit
        cwd=$(readlink "/proc/$pid/cwd") || exit
        cd "$cwd" 2>/dev/null
        seen=
        while IFS= read -r -d "" a; do
            case $a in
                -*|"") continue ;;
                file://*) a=\${a#file://}; printf -v a %b "\${a//%/\\\\x}" ;;
            esac
            [ -e "$a" ] || continue
            top "$a" && exit
            case $(realpath -- "$a") in "$HOME"/*) seen=1 ;; esac
        done < <(tail -z -n +2 "/proc/$pid/cmdline")
        # opened with one of its own files that is in no repo: where it was launched from does not count
        [ "$seen" ] || top "$cwd"
    `


    // Android Studio / JetBrains: the title is "project" or "project – file",
    // and the name need not be the folder's
    property string ideTitle: ""
    Process {
        id: ideP
        property int myGen: 0
        stdout: StdioCollector { onStreamFinished: { if (!root.stageDone(ideP.myGen)) root.gitAt(root.ideProject(text, root.ideTitle), ideP.myGen); } }
    }
    function ideProject(xml, title) {
        const dec = x => x.replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(+n)).replace(/&lt;/g, "<").replace(/&gt;/g, ">")
            .replace(/&quot;/g, "\"").replace(/&apos;/g, "'").replace(/&amp;/g, "&");
        const opened = new Set();
        let best = "", len = 0;
        const entry = /<entry key="([^"]*)">([\s\S]*?)<\/entry>/g;   // el JS de QML no tiene matchAll
        for (let e; (e = entry.exec(xml));) {
            const path = dec(e[1]).replace("$USER_HOME$", home);
            if (/ opened="true"/.test(e[2])) opened.add(path);
            const names = [path.split("/").pop()];
            for (const re of [/ frameTitle="([^"]*)"/, /name="customProjectName" value="([^"]*)"/]) {
                const m = e[2].match(re);
                if (m) names.push(dec(m[1]));
            }
            // gana el nombre más largo: «App» no debe llevarse la ventana de «App - demo»
            for (const n of names)
                if (n.length > len && (title === n || [" – ", " - ", " ["].some(x => title.startsWith(n + x)))) { best = path; len = n.length; }
        }
        // diálogos (Settings…) y títulos sin proyecto: si solo hay uno abierto, es ese
        return best || (opened.size === 1 ? [...opened][0] : "");
    }


    // the focused window is in no repo (or there is none): the piece hides
    function clear() {
        repo = ""; branch = ""; upstream = ""; ahead = 0; behind = 0; staged = 0; modified = 0; untracked = 0; conflicts = 0;
        stash = 0; guarded = false; subject = ""; when = ""; ci = ""; ciName = ""; ghRepo = "";
    }
    function gitAt(dir, myGen) {
        if (!dir) return clear();
        gitP.myGen = myGen;
        gitP.exec(["timeout", "4", "sh", Quickshell.shellPath("services/dev-status.sh"), dir]);
    }
    Process {
        id: gitP
        property int myGen: 0
        environment: root.safeEnv
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.stageDone(gitP.myGen)) return;
                if (!text.trim()) return root.clear();
                let s = 0, m = 0, u = 0, c = 0, ab = [0, 0], head = "", up = "", oid = "", root_ = "", stash = 0, log = "", guard = false, remote = "";
                for (const l of text.split("\n")) {
                    if (l.startsWith("root=")) root_ = l.slice(5);
                    else if (l.startsWith("remote=")) remote = l.slice(7);
                    else if (l === "guarded=1") guard = true;
                    else if (l.startsWith("# branch.head ")) head = l.slice(14);
                    else if (l.startsWith("# branch.oid ")) oid = l.slice(13, 20);
                    else if (l.startsWith("# branch.upstream ")) up = l.slice(18);
                    else if (l.startsWith("# branch.ab ")) { const p = l.slice(12).split(" "); ab = [parseInt(p[0]) || 0, -(parseInt(p[1]) || 0)]; }
                    else if (l.startsWith("1 ") || l.startsWith("2 ")) { if (l[2] !== ".") s++; if (l[3] !== ".") m++; }
                    else if (l.startsWith("u ")) c++;
                    else if (l.startsWith("? ")) u++;
                    else if (l.startsWith("stash=")) stash = parseInt(l.slice(6)) || 0;
                    else if (l.startsWith("log=")) log = l.slice(4);
                }
                if (!root_) return root.clear();
                const cut = log.lastIndexOf("|");
                const changed = root.repo !== root_ || root.branch !== head;
                root.repo = root_;
                root.branch = head === "(detached)" ? oid : head;
                root.upstream = up;
                root.ahead = ab[0]; root.behind = ab[1];
                root.staged = s; root.modified = m; root.untracked = u; root.conflicts = c;
                root.stash = stash;
                root.guarded = guard;
                root.subject = cut < 0 ? log : log.slice(0, cut);
                root.when = cut < 0 ? "" : log.slice(cut + 1);
                // owner/repo for gh, parsed here so gh never runs in the repo:
                // https://github.com/o/r(.git) and git@github.com:o/r(.git)
                const gm = remote.match(/github\.com[/:]([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+?)(?:\.git)?$/);
                root.ghRepo = gm ? gm[1] + "/" + gm[2] : "";
                if (changed) { root.ci = ""; root.ciName = ""; if (root.active) root.ciCheck(); }
            }
        }
    }

    function ciCheck() {
        if (!on || !active || !ghRepo || !branch || !ghOk || ciP.running) return;
        const k = ghRepo + "@" + branch;
        if (Date.now() - (ciAt[k] ?? 0) < 90000) return;
        ciAt = Object.assign({}, ciAt, { [k]: Date.now() });
        // from home, about owner/repo: the repo's config is never read by gh
        ciP.exec(["sh", "-c", "cd \"$HOME\" && exec timeout 10 gh run list -L 1 -b \"$1\" --repo \"$2\" --json status,conclusion,name",
            "galaga-ci", branch, ghRepo]);
    }
    property bool ghOk: false
    Process {
        running: root.on
        command: ["sh", "-c", "command -v gh >/dev/null"]
        onExited: code => root.ghOk = code === 0
    }
    Process {
        id: ciP
        environment: root.safeEnv
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null;
                try { r = JSON.parse(text)[0]; } catch (e) {}
                if (!r) { root.ci = ""; root.ciName = ""; return; }
                root.ciName = r.name ?? "";
                root.ci = r.status !== "completed" ? "run" : r.conclusion === "success" ? "ok" : r.conclusion === "failure" ? "fail" : "other";
            }
        }
    }

    // ------------------------------------------------------------ clicked actions
    // fetch is the user's click in their repo, but repo-configured commands
    // still do not run: safeEnv overrides them, ssh is the user's own, and
    // credential helpers stay off -- an https remote that needs one fails
    // here rather than running what the repo named
    property bool fetching: false
    function fetch() {
        if (!repo || fetching) return;
        fetching = true;
        fetchP.exec(["timeout", "60", "git", "-C", repo, "fetch", "--quiet"]);
    }
    Process {
        id: fetchP
        environment: Object.assign({}, root.safeEnv, { GIT_SSH_COMMAND: "ssh" })
        onExited: { root.fetching = false; root.probe(); }
    }
}
