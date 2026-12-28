# Personal fork: how it works

This branch, `features/tiliakoos`, is the newest stable Syncthing release plus personal changes. `main` mirrors upstream. Both machines run the binary built from this branch: a Mac, under the official menu bar app, and a Linux server, as a systemd user service.

| Do this | Command |
|---|---|
| Update to the newest stable release | `local/syncthing-local.sh update` |
| Try your own changes | commit them on this branch, then `local/syncthing-local.sh install` |
| See if a release is out | `local/syncthing-local.sh check` (also runs weekly, with a notification) |

- If a new version does not start, the script puts the previous one back.
- If a release conflicts with your changes, `update` stops before it installs anything.
- The server's address is in `~/.config/syncthing-local/env`, because this repository is public. Folders, devices and ignore patterns are in Syncthing's own settings and in each folder's `.stignore`.

## How the Mac runs this build

The menu bar app has a setting for which Syncthing it starts. It must stay set, or the app starts its own copy:

```sh
defaults write com.github.xor-gate.syncthing-macosx Executable "$HOME/.local/lib/syncthing/syncthing"
```
