# Build and install GKleaner without a Mac

GitHub builds the app on one of its Macs in the cloud. You then install it from your Windows PC with Sideloadly, using a free Apple ID. No Mac or Xcode needed.

**What you need**
- A Windows PC and your iPhone's USB cable
- A free GitHub account
- An Apple ID (your normal one works; some people create a spare one for sideloading)

Allow about an hour the first time. Later updates take about 15 minutes.

---

## Part 1 — Put the project on GitHub (once)

1. Go to **github.com** and sign up (free). Verify your email.
2. Top right **+** → **New repository**.
   - Name: `GKleaner`
   - Choose **Private**
   - Leave "Add a README" **unticked**
   - Click **Create repository**
3. On the new empty page, click the link **uploading an existing file**.
4. Unzip `GKleaner-phase4.zip` on your PC. Open the `GKleaner` folder inside, so you can see `GKleaner.xcodeproj`, `GKleaner`, `Config`, `.github`, `README.md`.
5. Select **everything inside** that folder (Ctrl+A) and drag it onto the GitHub page. Don't drag the outer `GKleaner` folder itself.
6. Wait until all files are listed, then click **Commit changes** at the bottom.
7. Check the repository page shows `.github`, `Config`, `GKleaner`, `GKleaner.xcodeproj` at the top level.

**If `.github` didn't upload** (no `.github` folder on the page):
- Click **Add file** → **Create new file**.
- In the name box type `.github/workflows/build.yml` (the slashes create the folders).
- Open `.github\workflows\build.yml` from the unzipped folder in Notepad, copy all of it, and paste it into the big box.
- Click **Commit changes**.

## Part 2 — Let GitHub build it

1. Click the **Actions** tab of your repository. If asked, click **I understand my workflows, go ahead and enable them**.
2. A run called **Build GKleaner** starts by itself after each upload. If none is running, click **Build GKleaner** on the left → **Run workflow** → **Run workflow**.
3. Wait 5–15 minutes. Click the run to watch.

**If it fails (red ✗):** click the run. Under **Build errors**, copy everything in the grey box and paste it to Claude. Claude will send fixed files (see Part 5 to upload them).
If that box is empty, scroll down to **Artifacts**, download **build-log**, and send Claude the lines containing `error:`.

**If it succeeds (green ✓):** scroll down to **Artifacts** and download **GKleaner-ipa**. Unzip it to get `GKleaner-unsigned.ipa`.

GitHub gives free accounts a monthly allowance of Mac build time for private repositories. Each build uses about 10 minutes of it, multiplied by 10 for Macs, so expect roughly 20 builds a month. Your usage is under your profile picture → Settings → Billing and licensing.

## Part 3 — Prepare Windows (once)

Sideloadly needs Apple's own versions of iTunes and iCloud, **not** the Microsoft Store versions.

1. If iTunes or iCloud from the Microsoft Store is installed, uninstall them (Settings → Apps).
2. Download and install from apple.com:
   - **iTunes for Windows (64-bit)** — apple.com/itunes → "Looking for other versions?" → Windows
   - **iCloud for Windows** — from Apple's support site (search "iCloud for Windows download")
3. Download **Sideloadly** from **sideloadly.io** (only from that site) and install it.
4. Restart the PC.

## Part 4 — Install on the iPhone

1. Connect the iPhone with the cable. Unlock it and tap **Trust** if asked.
2. Open **Sideloadly**. Your iPhone should appear at the top.
3. Drag `GKleaner-unsigned.ipa` onto Sideloadly (or click the IPA icon and choose it).
4. Type your Apple ID email in the Apple account box. Click **Start**.
5. Enter your Apple ID password when Sideloadly asks, and the 6-digit code that appears on your iPhone. Sideloadly sends these to Apple only, to sign the app.
6. Wait for **Done**.
7. On the iPhone:
   - Settings → **Privacy & Security** → **Developer Mode** → On. The iPhone restarts; tap **Turn On** afterwards. (This option only appears after the first install.)
   - Settings → **General** → **VPN & Device Management** → your Apple ID → **Trust**.
8. Open **GKleaner**.

## Part 5 — Updates from Claude

When Claude sends fixed or new files:
1. In your GitHub repository, open the folder the file belongs in (for example `GKleaner/Views`).
2. **Add file** → **Upload files**, drag the new file in, then **Commit changes**. A file with the same name is replaced.
3. A new build starts by itself (Part 2). Download the new `GKleaner-ipa` and install it with Sideloadly (Part 4). Your GKleaner settings and scan are kept, as long as you use the same Apple ID.

If Claude sends a whole new zip, it's easier to delete the repository's files and upload everything again, or ask Claude for just the changed files.

## Every 7 days

With a free Apple ID, the app stops opening after 7 days. Your data stays. To renew, connect the iPhone and run Sideloadly again with the same .ipa (steps 1–6 of Part 4).

To renew automatically instead, use **AltStore** (altstore.io) in place of Sideloadly. It renews over Wi-Fi when your PC is on and the iPhone is on the same network.

Other limits of a free Apple ID: at most 3 sideloaded apps at once, and 10 new app IDs a week.

## If something goes wrong

- **Sideloadly doesn't see the iPhone:** reinstall iTunes from apple.com (not the Store), unlock the iPhone, use a different cable or port.
- **"Your maximum App ID limit has been reached":** wait 7 days, or use the same .ipa you installed before (don't change the bundle ID).
- **App opens then closes immediately:** Developer Mode isn't on, or the 7 days have passed. Run Sideloadly again.
- **Build fails with "Unable to find a destination" or no Xcode 26:** tell Claude. GitHub occasionally changes which Macs are available, and the build file may need a small change.
