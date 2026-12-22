# Vee Android build verification

An offline source snapshot for testing selected Android UI and room-state contracts. It is not the complete Vee app, an APK download, live service code, or an open-source license grant. All test identities and service interactions are fixtures, and all notices in the sample UI are fictional. This build does not connect to an account, room, microphone, or deployed service.

With Flutter 3.50.3, run `flutter pub get --enforce-lockfile`, `flutter analyze --no-pub` and `flutter test --no-pub`. The optional manual GitHub workflow compiles an unsigned Android variant and does not keep or upload an APK. Do not add live credentials or keys. See [third-party notices](THIRD_PARTY_NOTICES.md) for the terms accompanying upstream build files.
