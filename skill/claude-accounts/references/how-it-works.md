# How Claude Accounts works

Read this when an account will not start, when a Claude update breaks something, or when the user asks
how it works. Everything here was established by testing on macOS 27 with Claude Desktop 7.37 (November
2026). A later Claude may behave differently; the "What to re-check" section says what to look at first.

## The idea

Claude Desktop keeps everything for one login in one data folder
(`~/Library/Application Support/Claude`) and allows one running copy per data folder. Started with
`--user-data-dir=<another folder>`, it runs as a second, independent copy with its own login. The
commercial tools (Multi-Claude, DoubleClaude, Parall) all rest on that.

The hard part is making that second copy a real, separate Mac app: its own name, icon, Dock tile and
Command-Tab entry, startable from the Dock with no arguments.

## The layout of one account app

```
Claude Work.app/Contents/
  Info.plist          Claude's own Info.plist with a new identifier, display name and icon
  profile.json        the data folder for this account
  MacOS/launcher      refreshes the copy below if Claude was updated, then execs MacOS/Claude
  MacOS/Claude     -> Runtime/Claude.payload/Contents/MacOS/Claude
  Frameworks       -> Runtime/Claude.payload/Contents/Frameworks
  Resources/          links to Claude's resources, plus AppIcon.icns (Claude's logo, recolored)
  Runtime/Claude.payload   untouched copy-on-write copy of /Applications/Claude.app
```

The launcher (`Sources/Launcher/main.swift`) is the program macOS starts. It replaces itself with Claude
by `execv` of `Contents/MacOS/Claude`, the link, passing `--user-data-dir`. The layout is written by
`Core.syncRuntime` and `Core.writeSkeleton` in `Sources/Core/Core.swift`.

## Why it has to be this layout

Each simpler layout was tried and failed:

| Tried | Result |
|---|---|
| Launcher execs `/Applications/Claude.app/Contents/MacOS/Claude` directly | Runs, but macOS registers it as a second plain "Claude". No own name, icon or Dock tile. macOS takes an app's identity from where its program file is. |
| Setting the `CFProcessPath` environment variable to fake the location | Ignored. |
| A thin app whose `MacOS/Claude`, `Frameworks` and `Resources` link into `/Applications/Claude.app` | Gets its own identity, then dies. Claude's sandboxed helper processes may only read inside the app they were started from, cannot see the real Claude's files, and exit with `Unable to find helper app`. |
| A full copy of Claude with an edited `Info.plist` | Killed at launch (exit 137). Claude carries restricted entitlements, so macOS validates its whole signature, `Info.plist` included. The kernel log says `Code has restricted entitlements, but the validation of its code signature failed`. |
| An untouched copy nested inside a thin app, started through a link (this layout) | Works. The link's location gives the outer app's identity; the real files are inside the outer app, so the helpers can read them; the copy is byte-identical, so Anthropic's signature holds. |

## Details that each fixed a real failure

- **`CFBundleName` stays `Claude`** in the outer `Info.plist`. Claude finds `Claude Helper.app` by that
  name. Only `CFBundleDisplayName` and `CFBundleIdentifier` change.
- **The outer `Info.plist` is a copy of Claude's**, not a fresh one, so keys Claude reads at startup (its
  integrity record for `app.asar`, usage descriptions) are present. It is rewritten from the new copy at
  every refresh, because the integrity record changes with each Claude version.
- **`DISABLE_UPDATE_CHECK=1`** is set by the launcher. It is a switch in Claude's update component
  (Squirrel). Without it, an account would try to update itself, and its update would target the outer app.
  Accounts instead copy the installed Claude again at next launch, when its version differs and the
  account is not running.
- **The copy is made with `cp -c`**, an APFS clone: instant and free until the files diverge. On a volume
  that is not APFS it becomes a full copy of about 700 MB per account.
- **macOS registers the inner copy as an app every time an account starts.** That copy has the real
  Claude's identifier and claims `claude://` links, so left registered it could be handed links meant for
  the real Claude. The launcher removes it from the registry a few seconds after start (`Core.hidePayload`
  runs `lsregister -u`), and the controller removes it again if it ever sees it. It is named
  `Claude.payload`, not `.app`, so Spotlight and Launchpad never show it.
- **Sign-in links.** Sign-in finishes in the browser and returns as a `claude://` link. macOS gives such a
  link to one app, and Claude claims the scheme for itself every time it starts. A sign-in link delivered
  to the wrong Claude could sign that Claude in to the other account. So the outer app declares the
  `claude` scheme, and the controller keeps the handler on the Claude that was in front last
  (`Store.routeLinks`), returning it to the real Claude when an account quits.
- **Each account has its own preferences domain and caches** (they follow the outer identifier). They share
  the "Claude Safe Storage" keychain item with the real Claude. No keychain prompt appeared in testing,
  which fits: the running program is Anthropic's signed binary.

## What to re-check after a Claude update breaks an account

Work down this list. Each item has a quick test.

1. **Does a plain second copy still work?** With the account quit:
   `"/Applications/Claude.app/Contents/MacOS/Claude" --user-data-dir=/tmp/claude-probe-data`.
   A signed-out Claude window means the data-folder switch still works. Stop it with `kill -TERM` on that
   one process, found by its `--user-data-dir` argument. If this fails, the whole approach needs
   rethinking; look in Claude's `app.asar` for how it now chooses its data folder.
2. **Why was the account killed or why did it exit?** Run the launcher in a terminal to see Claude's own
   output: `"<account app>/Contents/MacOS/launcher"`. Then the system's view:
   `/usr/bin/log show --last 1m --predicate 'process == "kernel" OR process == "amfid"' | grep -i claude`.
3. **Helper lookup.** `Unable to find helper app` in that output means the helper's name or location
   changed. Compare `ls /Applications/Claude.app/Contents/Frameworks` with what `writeSkeleton` links.
4. **New top-level folders in Claude's `Contents`.** If Claude gains a folder beside `Frameworks` and
   `Resources` that it reads at startup, link it in `writeSkeleton` the same way.
5. **The update switch.** `strings "/Applications/Claude.app/Contents/Frameworks/Squirrel.framework/Versions/A/Squirrel" | grep DISABLE_UPDATE_CHECK`
   should still print the name. If Claude moves to a different updater, find its off switch before letting
   accounts run for long.

To search Claude's bundled code, do not `grep` it with wide context: `app.asar` is about 100 MB of
minified JavaScript on a few enormous lines, and that takes minutes. Memory-map it in Python and use
`re.finditer`, printing a few hundred bytes either side of each hit.

## Where things live

| What | Where |
|---|---|
| Controller app | `/Applications/Claude Accounts.app` |
| Account apps | `~/Applications/Claude Accounts/Claude <Name>.app` |
| Account data (sign-in, settings) | `~/Library/Application Support/Claude Accounts/profiles/<id>/` |
| Account list | `~/Library/Application Support/Claude Accounts/profiles.json` |
| Logs from every account | `~/Library/Logs/Claude`, mixed with the real Claude's |

## Source map

| File | Does |
|---|---|
| `Sources/Core/Core.swift` | Paths, the account layout, copying Claude, finding running accounts. Shared by both programs. |
| `Sources/Launcher/main.swift` | The program inside each account app. |
| `Sources/App/Store.swift` | The controller's state: accounts, running apps, link routing, creating and deleting. |
| `Sources/App/App.swift` | The window, the menu bar item, the new-account form. |
| `Sources/App/IconMaker.swift` | Recolors Claude's icon. |
| `Sources/App/Doctor.swift` | The `--doctor` check. |
| `build.sh` | Compiles both programs with `swiftc` and assembles the app. |
