# noemt Mail Mobile (`dev.noemt.noemt_mail`)

Dedicated Flutter Android & iOS phone/tablet Mail & Calendar client for Nethestia (`webmail.noemt.dev`), replacing the retired server Dart monolith.

- **Package ID**: `dev.noemt.noemt_mail`
- **Runtime**: Flutter (`material_ui`)
- **Requires**: `sso`, `mail`, `design` | **Optional**: `docs`

## Features

- **Adaptive Phone & Tablet Split-Pane**: Single-column inbox -> reader navigation on phones; master-detail split pane + collapsible folder sidebar on tablets.
- **Full Mail & Calendar Workflow**: Multi-folder IMAP browsing, search, read/starred flagging, delete, reply/forward/compose, Calendar tab, one-tap **Archive to Docs** (`docs.noemt.dev`), and unread inbox notifications (`flutter_local_notifications`).

## Hooking & Auth

- **Dual Login Support**: Authenticates via `noemt_sso` (including 2FA) or direct mailbox JWT (`POST /api/auth/login` -> bearer token on `https://webmail.noemt.dev/api/*`).
- **Backend Endpoints (`mail`)**: `GET /api/mail/boxes`, `GET /api/mail/:box`, `GET /api/mail/:box/:uid`, `POST /api/send`, `GET /api/calendar`, `GET /api/notifications/unread`.

## Build & Verify

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter build ios --no-codesign
```
