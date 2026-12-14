# Morrow

A podcast app for one person, for an iPhone 7 on iOS 15 installed with TrollStore.

- **Your morning show.** Open the app and Juno and Ravi make today's episode right there on the phone. Chapter one
  is ready in about 30 seconds and the rest records while you listen. They read your calendar, reminders, weather,
  Gmail (through Composio), Slack, GitHub and Intercom, then add a study check-in, what needs you, what you're
  waiting on, the news, and your topics.
- **Shows about anything.** Name a topic and Morrow designs a show for it: name, colour, cadence, and a recurring
  expert guest. An episode is researched and recorded fresh when you tap play. Morrow also suggests new shows
  from topics that keep coming up in your week.
- **Cut in.** Tap the mic, ask anything, and the hosts answer in a short clip. Then the episode picks up where it
  stopped.
- **Real podcasts too.** Search Apple's directory, follow shows, and download episodes to play offline.
- **Read-only.** Morrow never sends, replies to or changes anything in your accounts.

Hack Club AI (`ai.hackclub.com`) writes the scripts and ElevenLabs v3 records the voices. All AI spending is held
under a daily cap, $1 by default. As the day's spend climbs, scripts get shorter and use a cheaper model.

## Install

1. Every push to `main` builds `Morrow.tipa` on GitHub Actions and attaches it to a release.
2. On the iPhone, open the latest release in Safari, download `Morrow.tipa`, then tap Share › TrollStore.
3. Open Morrow, go to **You › Keys**, and paste your **Hack Club AI** and **ElevenLabs** keys. Everything else is
   optional:

| Key | What it adds |
|---|---|
| Composio | Gmail: inbox and "waiting on" for every Gmail account you connected on composio.dev |
| Slack user token | DMs, mentions and the channels you list |
| GitHub token | Notifications, review requests, failing CI |
| Intercom token | HCB tickets waiting on your reply |

Keys are stored in the iPhone's Keychain. If a fake-signed build can't reach the Keychain, they go in a
data-protected file in the app's own storage instead. They are never in this repo.

## Layout

```
App/            SwiftUI app (iOS 15): screens, player, Keychain, EventKit, speech
Kit/            MorrowKit: models, budget, Hack Club AI, ElevenLabs, sources, script writer, studio
design/         The design PNGs the screens follow
scripts/        package.sh (ldid fake-sign → .tipa), screenshots.sh (demo-mode simulator shots)
project.yml     XcodeGen
```

## Develop

- `make test` runs the MorrowKit tests in a Swift container (podman or docker), with no Mac needed.
- CI builds the app with Xcode 16 for iOS 15 and takes simulator screenshots of every screen in demo mode. To
  look around without keys, launch with `-demo`.
