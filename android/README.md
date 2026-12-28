# Android files

| | |
|---|---|
| `icons/` | The app's icon, and the script that draws it |
| `sideload.keystore` | The key the app is signed with |
| `try_on_emulator.sh` | Installs the app on a virtual phone and tries it. GitHub runs this after every build |

## The signing key

Android only installs an update if it is signed with the same key as the app
it replaces. So that updates work on your own phones, the key is kept here and
its password (`sprocket`) is written in the build file. Anyone who can read
this repository could sign an app that your phone would accept as an update to
Sprocket. While the repository is private, that is you.

Before making it public, or putting the app in a store, make a key of your own
and keep it out of the repository:

```
keytool -genkeypair -keystore my.keystore -alias mykey -keyalg RSA -keysize 4096 -validity 10000
```

Give it to GitHub as repository secrets and use those in
`.github/workflows/android.yml` in place of `sideload.keystore`. Phones that
have the old version must uninstall it first; *Send this project* saves your
music beforehand.
