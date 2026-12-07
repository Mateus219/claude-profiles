# Claude Profiles

Use several Claude accounts on one Mac, each in its own Claude Desktop app, running side by side.

Claude Desktop keeps only one account signed in. If you work with accounts on different e-mail addresses, for example for two companies, you have to sign out and back in every time you switch. Claude Profiles fixes that. Create a profile called **Acme**, sign in once, and you get an app named **Claude Acme** in Applications. Open it from Spotlight, Launchpad or the Dock. It stays signed in to its own account while your regular Claude app stays signed in to yours.

> **Not affiliated with Anthropic.** Claude is a trademark of Anthropic, PBC. This project doesn't modify or redistribute Claude Desktop. It only starts the copy you already have installed.

## How it works

Claude Desktop is an Electron app, and Electron apps accept a `--user-data-dir` option that tells them where to keep their data (sign-in, settings, local state). Each profile is:

- a data folder: `~/Library/Application Support/Claude-Profiles/<name>`
- a small launcher app, `Claude <name>.app`, in `/Applications` (or `~/Applications` if you aren't an admin). It runs:

  ```bash
  open -n -b com.anthropic.claudefordesktop --args --user-data-dir="…/Claude-Profiles/<name>"
  ```

The launcher finds Claude by its bundle id, so updating or moving Claude.app doesn't break it. The launcher's icon is copied from your installed Claude.app.

## Install

1. Download `ClaudeProfiles-<version>.zip` from [Releases](../../releases) and unzip it.
2. Move **Claude Profiles.app** to Applications.
3. The app isn't notarized by Apple, so the first time you open it, **right-click it → Open → Open**. On macOS 15 and later you may need **System Settings → Privacy & Security → Open Anyway** instead. Or run:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/Claude Profiles.app"
   ```

Requires macOS 13 or later and [Claude Desktop](https://claude.ai/download).

## Use

1. Open **Claude Profiles** and click **+** (or press ⌘N).
2. Type a name, for example `Acme`. This creates **Claude Acme** in Applications.
3. Click **Sign In** and sign in with the account for that profile. You only do this once.
4. From then on, type **Claude Acme** in Spotlight. All your profiles and your regular Claude can run at the same time.

The ⋯ menu next to each profile has **Sign In Again**, **Show in Finder**, **Rebuild App** (if a launcher got deleted) and **Remove**. Remove moves the app and the profile's local data to the Trash. Your chats stay in your Claude account.

### Bring your existing chats into a profile

Each profile starts empty. Chats and Cowork sessions you made earlier in the regular Claude app stay there, because Claude keeps them in its own data folder. To move them into a profile:

1. Click **Import from Regular Claude** (the ↓ button in the toolbar).
2. Pick the profile for the account that is signed in to the regular Claude app.
3. Click **Import**. Claude Profiles closes all Claude windows and copies the regular app's data (chats, Cowork sessions, settings, sign-in) into the profile. On APFS the copy is a clone, so it's quick and uses almost no extra space.

The regular Claude app isn't changed. What the profile had before is backed up. If you picked the wrong profile, choose **Undo Import…** in its ⋯ menu to restore it. The data that replaced it goes to the Trash.

CLI: `./cli/claude-profiles.sh import Acme` and `./cli/claude-profiles.sh undo-import Acme`.

### Why does signing in close my other Claude windows?

After you sign in in the browser, the browser sends you back to Claude through a `claude://` link. macOS delivers that link to only one running Claude, so if several are open, the sign-in can end up in the wrong one. Claude Profiles closes the others first, then opens the profile you're signing in to. Once you're signed in, open the rest again. After that, they all run side by side.

## Good to know

- **Same Dock icon.** Every running profile shows Claude's icon in the Dock. The account name in the lower left of each window tells you which one you're in.
- **Claude Code settings are shared.** Claude Code's local configuration (`~/.claude`) isn't part of the profile, so it's the same for every profile.
- **Updates apply everywhere.** All profiles run the same Claude.app, so updating Claude updates them all.
- Same-email accounts (a personal account and a Team account on one address) don't need this. Switch between them from your name in the lower left of Claude.

## Command-line version

`cli/claude-profiles.sh` does the same from Terminal:

```bash
./cli/claude-profiles.sh add Acme Globex   # creates "Claude Acme" and "Claude Globex"
./cli/claude-profiles.sh login Acme        # first sign-in
./cli/claude-profiles.sh open Acme
./cli/claude-profiles.sh list
./cli/claude-profiles.sh import Acme        # copy chats from the regular Claude app
./cli/claude-profiles.sh undo-import Acme   # undo that
./cli/claude-profiles.sh remove Acme
```

The CLI and the app use the same folders, so profiles made with one show up in the other.

## Build from source

```bash
git clone <this repo> && cd claude-profiles
./scripts/build-app.sh                 # universal app, needs Xcode
UNIVERSAL=0 ./scripts/build-app.sh     # this Mac only, Command Line Tools are enough
open build                             # Claude Profiles.app + zip
```

For a quick run while developing: `swift run`.

### Releases

GitHub Actions builds the app on every push and pull request. Push a tag to publish a release with the zip attached:

```bash
git tag v0.1.0 && git push origin v0.1.0
```

## Uninstall

Remove your profiles in the app first (or delete the `Claude <name>.app` launchers), then delete **Claude Profiles.app** and `~/Library/Application Support/Claude-Profiles` (it also holds the import backups in the hidden `.backups` folder).

## License

[MIT](LICENSE)
