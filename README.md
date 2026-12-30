# Lire
Build without installing anything (Android):
1. Create a GitHub repository and upload every file in this folder, keeping the folders.
2. If `.github/workflows/build.yml` did not upload (it is a hidden folder), use Add file > Create new file, type that path, and paste its contents.
3. Open the Actions tab and wait for "Build app" to finish.
4. Open the run, download "lire-app", unzip it, and open the APK on your phone. Allow installs from that source.
5. If there is no sound, download the French voice in your phone's text-to-speech settings.

debug.keystore is a throwaway key so updates install over the old app. Do not use it to publish to a store.
