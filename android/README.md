# Android files

| | |
|---|---|
| `icons/` | The app's icon, and the script that draws it |
| `sideload.keystore` | The key the app is signed with |
| `try_on_emulator.sh` | Installs the app on a virtual phone and tries it. GitHub runs this after every build |

## Two versions on one phone

To try something new and keep the app you have as it is, give the new one another
`package/unique_name` and `package/name` in `export_presets.cfg` (both are there twice, for
the app and for its self-test), and call `try_on_emulator.sh` with `PKG=` that name. Android
then treats it as another app, with its own storage. Version 0.7 was tried like that before
it became an update. Music gets from one to the other with *Send this project* and *Open a
project file*.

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

## Registering with Google

During 2027 Android phones everywhere start to refuse apps whose developer is
not registered with Google, unless the phone's owner has allowed them (see the
[main README](../README.md#put-it-on-a-phone)). For your own phones that switch
is enough. The other way is to register: Google has a free account for hobby
projects, without an identity document, for up to 50 devices
([details](https://developer.android.com/developer-verification)). An app is
registered together with its signing key, so make your own key first.
