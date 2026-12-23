# Extensions

Kaset can load browser extensions that work with Safari/WebKit. No extensions are included by default, so you choose what to add.

## Managing Extensions

Open **Settings** (⌘,) and navigate to the **Extensions** tab.

### uBlock Origin Lite and SponsorBlock

Kaset supports these two extensions directly:

| Extension | App Store app | GitHub releases |
|---|---|---|
| uBlock Origin Lite | uBlock Origin Lite | <https://github.com/uBlockOrigin/uBOL-home/releases> |
| SponsorBlock | SponsorBlock | <https://github.com/ajayyy/SponsorBlock/releases> |

#### From the App Store

If the extension's Mac App Store app is installed on this Mac, it appears under **Installed Extensions** on its own, turned off and marked **Review Required**, the way Safari lists extensions from installed apps. Kaset downloads nothing and copies nothing. The **On the App Store** section has a **View in App Store** button for each one and says **Installed** once Kaset has picked it up. **Get Extensions** opens the App Store's Safari extensions page, the same one Safari's **Browse Extensions** opens. Only these two App Store extensions show up in Kaset automatically; other Safari extensions from the App Store can't be added.

1. Turn on the switch next to the extension.
2. Review the access the extension asks for, then click **Turn On**.
3. Restart Kaset to load it.

Kaset looks for these apps whenever you open Settings › Extensions or switch back to Kaset, so an app you install while Settings is open shows up when you return. The App Store keeps the extension up to date; Kaset shows its current version and source, for example **Enabled · 6.1.6 · App Store**. To stop using it, turn it off. To remove it from the list, delete the App Store app: the row then says **App Store app not found**, the extension stops loading, and a remove button appears. If an App Store update asks for different access, the extension turns off at the next launch and its row says **Review Required** until you turn it on and review it again.

#### From GitHub

Extensions whose App Store app isn't installed are listed under **Available Extensions**.

1. Click **Install**. Kaset downloads the latest Safari build from the project's official GitHub release and checks it against the SHA-256 checksum GitHub publishes for it.
2. Review the access the extension asks for, then click **Turn On**.
3. Restart Kaset to load it.

For copies downloaded from GitHub, Kaset checks for new releases shortly after launch and then once a day. You can also click **Check for Updates** in the Installed Extensions header.

- If the new version asks for the same access, Kaset installs it on its own. The row says **Updated. Restart Kaset to apply.** and the new version loads the next time Kaset starts. Your extension settings are kept.
- If the new version asks for different access, Kaset keeps running the current version and shows **Review Version …** on the row. You also get a notification. The update is only used after you approve the new access.

### Adding an Extension

1. Click the **+** button in the Extensions tab header.
2. Choose the extension folder that contains `manifest.json`.
3. Kaset adds the extension to the list.
4. Restart Kaset to load it.

> **Compatibility:** Use a Safari/WebKit version of an extension when one is available. Chrome versions can sometimes work, but not always.

### Installing Other Extensions

For extensions not in **Available Extensions**, Kaset adds extension **folders**. It cannot install directly from the Safari App Store, Chrome Web Store, or a downloaded extension package. You need to choose a folder that contains a file named `manifest.json`.

Only use extensions from sources you trust.

#### Best option: use a Safari/WebKit version

If the extension offers a Safari/WebKit download, use that first. Download it, unzip it if needed, then add the folder that contains `manifest.json` in **Settings → Extensions**.

Useful official release pages:

- uBlock Origin Lite: <https://github.com/uBlockOrigin/uBOL-home/releases>
- SponsorBlock: <https://github.com/ajayyy/SponsorBlock/releases>

> **Note:** Apart from uBlock Origin Lite and SponsorBlock, Safari extensions from the Mac App Store are installed as apps that Kaset cannot add directly. Kaset needs the extension folder itself.

#### Fallback: copy the extension from Chrome, Edge, or Brave

Use this if you cannot find a Safari/WebKit version.

1. Install the extension in Chrome, Edge, or Brave:
   - [uBlock Origin Lite](https://chromewebstore.google.com/detail/ublock-origin-lite/ddkjiahejlhfcafbddmgiahcphecmpfh)
   - [SponsorBlock for YouTube](https://chromewebstore.google.com/detail/sponsorblock-for-youtube/mnjggcdmjocbbbhaepdhchncahnbgone)
2. Find the browser profile folder:
   - Chrome: open `chrome://version` and copy **Profile Path**. It is usually `~/Library/Application Support/Google/Chrome/Default`.
   - Microsoft Edge: usually `~/Library/Application Support/Microsoft Edge/Default`.
   - Brave: usually `~/Library/Application Support/BraveSoftware/Brave-Browser/Default`.
3. In Finder, choose **Go → Go to Folder…** and open the extension folder:

   ```text
   <Profile Path>/Extensions/<extension-id>/
   ```

   Use these extension IDs:

   | Extension | ID |
   |---|---|
   | uBlock Origin Lite | `ddkjiahejlhfcafbddmgiahcphecmpfh` |
   | SponsorBlock | `mnjggcdmjocbbbhaepdhchncahnbgone` |

4. Open the newest version folder inside it. The folder name usually looks like `2026.1.1.0_0` or similar.
5. Make sure that folder contains `manifest.json`.
6. In Kaset, open **Settings → Extensions**, click **+**, and choose that version folder.
7. Restart Kaset when prompted.

> **Tip:** If Kaset shows a version number instead of the extension name, copy that version folder somewhere else, rename the copy to something readable like `uBlock Origin Lite`, then add the renamed copy to Kaset.

### What to expect

- Extensions only affect Kaset. They do not change Safari, Chrome, or other browsers. Using an App Store copy in Kaset does not turn it on in Safari, and the reverse.
- Extensions also run while you use Kaset signed out. Kaset plays signed-out sessions in a private web data store, and an extension you turn on is allowed there.
- YouTube extensions usually affect the YouTube video player. They may not affect YouTube Music unless the extension supports `music.youtube.com`.
- If an extension does not work, try a Safari/WebKit version if one exists.
- Kaset copies the folder you choose. If an extension you added from a folder updates later, remove it from Kaset and add the newer version folder. Extensions installed from **Available Extensions** update automatically.

### Enabling / Disabling an Extension

Toggle the switch next to any extension. The change takes effect after a restart.

### Removing an Extension

Click the **trash** icon next to any extension, then restart Kaset.

## Behind the Scenes

- Kaset keeps its extension list in `~/Library/Application Support/Kaset/extensions.json`.
- When you add an extension, Kaset copies that folder into `~/Library/Application Support/Kaset/ManagedExtensions/`. App Store copies are read in place from the app in `/Applications` and are not copied.
- Kaset loads enabled extensions when the app starts.
- Extensions run inside Kaset's YouTube and YouTube Music web players.

## Troubleshooting

- **Manifest not found:** Make sure you selected the folder that contains `manifest.json`.
- **Extension not loading:** Restart Kaset after adding or enabling it.
- **Extension updates not appearing:** For an App Store copy, update the app in the App Store, then restart Kaset. For an extension downloaded from **Available Extensions**, click **Check for Updates**, then restart Kaset. For one added from a folder, remove it from Kaset, then add the newer version folder.
- **Still stuck:** Open Console.app and filter by `com.sertacozercan.Kaset`, then look for `Extensions` or `WebKit` messages.

## Architecture

See [ADR 0014](adr/0014-extensions.md) for the full architectural decision record, and [ADR 0053](adr/0053-extension-catalog-updates.md) for one-click installs, App Store copies, and automatic updates.
