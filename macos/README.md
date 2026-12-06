# Motion Desk for macOS

Motion Desk is a native SwiftUI workspace for organizing media, planning posts, keeping project notes, and reviewing social analytics.

## Features

- Dashboard with project activity and planning information.
- Media library with image, video and audio imports, collections, favorites, previews, and a mini player.
- Post planner with captions, hashtags, platforms, status, and scheduling.
- Project notes and social analytics, with placeholder Music and Insights views.
- Instagram and TikTok connection support.

## Open and run

Open `MotionDesk.xcodeproj` in Xcode, select the **MotionDesk** scheme and **My Mac**, then Run. The project targets macOS 15.7 and uses Swift 5 language mode. It was saved with Xcode 26.2 and has no third-party package dependencies.

To build from this directory without code signing:

```sh
xcodebuild -project MotionDesk.xcodeproj -scheme MotionDesk -configuration Debug -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

## Local connection configuration

The backed-up shared scheme contains empty, disabled connection variables. Supply your own values locally when using social connections. Do not commit credentials.

- `MOTION_DESK_INSTAGRAM_CLIENT_ID`
- `MOTION_DESK_INSTAGRAM_CLIENT_SECRET`
- `MOTION_DESK_INSTAGRAM_REDIRECT_URI`
- `MOTION_DESK_TIKTOK_CLIENT_KEY`
- `MOTION_DESK_TIKTOK_CLIENT_SECRET`
- `MOTION_DESK_TIKTOK_REDIRECT_URI`
- `MOTION_DESK_LOCALHOST_IDENTITY_PASSWORD`
- `MOTION_DESK_LOCALHOST_IDENTITY_PKCS12`

The default redirect URI in the application is `https://127.0.0.1:8787/`. The local HTTPS OAuth callback listener requires a locally configured PKCS#12 identity. Set `MOTION_DESK_LOCALHOST_IDENTITY_PKCS12` to the base64-encoded PKCS#12 contents and `MOTION_DESK_LOCALHOST_IDENTITY_PASSWORD` to its import password in your local Run scheme environment. The identity must be appropriate for the local callback host. Private identity material is excluded from this backup; those environment variables default to empty strings. Keep your identity file and values outside Git.

## Backup scope

This folder backs up application source and the shared Xcode project. Personal runtime data and imported media are not included. The running app stores these in `~/Library/Application Support/MotionDesk/`, including `motion-desk-store.json` and `ImportedAssets/`. Runtime data may contain OAuth tokens and should remain outside Git.

Screenshots are stored in the repository's `screenshots/` directory.
