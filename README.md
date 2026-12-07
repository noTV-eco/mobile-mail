# noemt Mail Mobile (`dev.noemt.noemt_mail`)

Flutter Android/iOS phone and tablet Mail & Calendar client for `webmail.noemt.dev`.

- Sign in with a noemt account, including authenticator/recovery-code verification. SSO cookies are stored in the platform secure store. An expired session returns to sign-in; an unreachable server preserves the stored session for retry.
- Phone inbox-to-reader navigation and tablet list/reader split pane, mailbox/folder selection, paged browsing and search, unread filtering, read/star flags, move and confirmed deletion.
- Compose, Cc/Bcc, attachments (25 files / 25 MiB), reply/reply-all and forward text with message threading headers. Leaving an edited message asks before discarding it. Sending reports when a Sent copy could not be saved, without resending the message.
- HTML mail runs with JavaScript disabled and remote images blocked until enabled. Attachments open through the device's file handler; supported PDFs/images can be saved to Docs.
- Shared calendar viewing, creation, editing and confirmed deletion. Device notification permission is optional; polling only runs while the app process is active and suppresses the initial notification backlog.
- English and German UI follows the account language, falling back to device language before sign-in.

The native client uses `/sso/login`, `/sso/2fa`, `/sso/logout` on `account.noemt.dev`, `/v1/session` on Webmail, and the authenticated `/v1/mail-service/*` gateway. It does not expose backend API keys or support the retired direct-mailbox JWT login.

## Build and verify

```sh
flutter pub get
flutter analyze
flutter test
ANDROID_HOME=/opt/android-sdk flutter build apk --release
# On a machine with Xcode:
flutter build ios --no-codesign
```

The Android release build currently uses the repository's debug signing configuration. Production signing and physical-device/iOS verification remain deployment work. Forwarding quotes the message body; it does not automatically reattach original files. Inline `cid:` images are not resolved. There is no background sync or offline message cache.
