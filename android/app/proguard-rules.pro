# Google Credential Manager loads this implementation through a provider bridge.
-if class androidx.credentials.CredentialManager
-keep class androidx.credentials.playservices.** { *; }
