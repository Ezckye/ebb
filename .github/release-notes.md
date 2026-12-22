An early release of Ebb, a Mac mixer that lives in the notch and mixes itself.

**New in 0.2:** the bottom of the mixer now shows your sound output. Set its volume there, or click its name to switch to another device. If another app uses your notch, Settings can move Ebb to the menu bar.

**Needs** macOS 26 or later and a Mac with Apple silicon.

## Install

1. Open `Ebb.dmg` and drag Ebb to Applications.
2. Open Ebb. macOS will say it cannot check the app for malicious software. Click **Done**.
3. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**. Then confirm.

macOS says this because Ebb is not notarized by Apple, which needs a paid developer account. GitHub built this file from the public code in this repository, and you can also [build it yourself](https://github.com/Ezckye/ebb#build).

macOS then asks for **System Audio Recording**, which Ebb needs to hear and adjust your apps. After an update, you may have to repeat both steps.
