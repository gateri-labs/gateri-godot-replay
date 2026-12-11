# Godot Asset Library submission: Gateri Replay

Fill the form at https://godotengine.org/asset-library/asset/submit (login required). Every field below is final except the release tag.
Tag `v1.2.3` is the release. Paste the full commit hash of that tag in the public repository into the commit field below.

| Field | Value |
|---|---|
| Asset name | Gateri Replay |
| Category | Tools (under Addons) |
| Godot version | 4.7 |
| Version string | 1.2.3 |
| Repository host | GitHub |
| Repository URL | https://github.com/gateri-labs/gateri-godot-replay |
| Issues URL | https://github.com/gateri-labs/gateri-godot-replay/issues |
| Download provider | GitHub (default) |
| Download commit | the full hash of `v1.2.3` in the public repository, read fresh at submit time |
| License | MIT |
| Icon URL | https://raw.githubusercontent.com/gateri-labs/gateri-godot-replay/v1.2.3/asset-store/icon.png |

The icon is 256 x 256 PNG, square. The form needs the repository to be public so the raw URLs and the download resolve.

## Description

Gateri Replay records a run of your fixed-tick Godot 4 game and replays it in a fresh process. When the replay doesn't match, it gives you the tick, the field and both values.

The tape holds the run's inputs and your game's state at checkpoints. The replay has to match at every checkpoint along the way. There's a headless command line for CI, an editor dock for recording, replaying and verifying, an InputMap adapter, and an optional GdUnit4 bridge in addons/gateri_replay_gdunit.

It checks your game. It doesn't make it deterministic. Exact replay needs a game that decides each tick from the recorded input and its own state. Best-effort mode shows you where yours doesn't.

Free, MIT licence. Tested with Godot 4.7.2 on Linux.

## Previews

| # | Type | Caption | Link | Thumbnail |
|---|---|---|---|---|
| 1 | image | The Scenarios dock | https://raw.githubusercontent.com/gateri-labs/gateri-godot-replay/v1.2.3/asset-store/screenshots/01-scenarios-dock.png | same URL (the form accepts it as the thumbnail) |
| 2 | image | Recording a take | https://raw.githubusercontent.com/gateri-labs/gateri-godot-replay/v1.2.3/asset-store/screenshots/02-recording.png | same URL (the form accepts it as the thumbnail) |
| 3 | image | Verifying a replay | https://raw.githubusercontent.com/gateri-labs/gateri-godot-replay/v1.2.3/asset-store/screenshots/03-verify.png | same URL (the form accepts it as the thumbnail) |
| 4 | image | The first divergence, with its tick and field | https://raw.githubusercontent.com/gateri-labs/gateri-godot-replay/v1.2.3/asset-store/screenshots/04-divergence.png | same URL (the form accepts it as the thumbnail) |

## What the download holds

`git archive` of the commit is the download. `.gitattributes` export-ignores everything except addons/gateri_replay/ and addons/gateri_replay_gdunit/, `LICENSE` and `README.md`.
Check it before submitting: `git archive --format=zip v1.2.3 -o /tmp/gateri-godot-replay.zip && unzip -l /tmp/gateri-godot-replay.zip`.
The `asset-store/` folder holds the icon and screenshots. An empty `.gdignore` stops Godot importing it, and `export-ignore` keeps it out of the download.

## Submit steps

1. Make the repository public and push the release tag `v1.2.3`.
2. Open the form above, sign in, and copy each field from this file.
3. Replace `v1.2.3` in the icon and preview links, and paste the full commit hash.
4. Submit. A moderator reviews it, and rejects an asset that doesn't run on Godot 4.7. An accepted asset isn't updated automatically. For a new version, edit the asset and change the version string and the commit hash.

