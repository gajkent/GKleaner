# GKleaner — Phases 1 to 4

Native iPhone app (Swift, SwiftUI). iOS 26 or later. All analysis happens on the phone.

## What it does

**Phase 1 — foundations**
- **Overview:** iPhone storage bar, "you could free about X", what's taking space in the photo library, and how much has been freed.
- **Grid review:** select all, select by day, delete in one go. Touch and hold to preview.
- **Exact duplicates:** shows the copy to keep. Tap another copy to keep that one instead.
- **Protection:** favourites, people, your albums, shared albums, the last 7 days and "Always keep" items are never suggested (changeable in Settings).
- Every delete asks you first, then iOS asks too. Deleted items go to Recently Deleted for 30 days.

**Phase 2 — smart analysis**
- **Similar shots:** photos taken within 10 minutes of each other are compared with Apple's on-device image matching. Near-identical shots are grouped and the best one (favourite, in an album, then sharpest, best exposed, highest quality, highest resolution) is suggested to keep.
- **Quality tags:** Blurry, Too dark, Overexposed, Accidental.
- **What the photo shows:** Document or receipt, Whiteboard or notes, Technical (wiring, panels, meters), Vehicle or traffic, Property damage, Other reference shot. These use Apple's scene labels, text recognition and Apple's "utility" flag.
- **Saved from another app:** images saved from Messages, WhatsApp, websites and other apps (JPEG/PNG, below camera resolution, no camera details in the file).
- **Deletability score:** 0–100 for every item, shown as High or Med badges on the grid, with the reasons in the preview (for example "Blurry · Similar shot · Over 6 months old"). Protected items always score 0.
- **New Smart Cleanups:** Likely junk, Similar shots, Blurry dark and accidental, Old reference photos, Saved images.
- **Filter builder:** tags grouped by type, plus minimum deletability. Any filter can be saved under a name as your own Smart Cleanup.
- **Grids** now have an "Older than 30 / 60 / 90 / 180 / 365 days" choice in the ••• menu.
- **Settings:** blur and similar-shot sensitivity, keep screen on while scanning.

**Phase 3 — review workflow**
- **Swipe review:** one photo at a time. Swipe left to delete, right to keep, up to decide later (or use the buttons). Undo is at the top right. Items you swipe left are deleted together at the end, so iOS asks only once. Kept items aren't shown again (reset in Settings → Review). Open it from Clean Up → Swipe review, or the stack button at the top of any cleanup.
- **Decide later:** a Smart Cleanup holding everything you set aside. Also available from the ••• button next to Delete when items are selected, and in the preview.
- **Export before delete:** every delete now offers "Export, then delete". Settings → Export before delete chooses:
  - **PC by cable:** originals are saved in GKleaner on the iPhone. On your PC, open Apple Devices (or iTunes) → your iPhone → Files → GKleaner and drag the Exports folder across. Then tap "clear exports" on the Overview. They're also visible in the iPhone's Files app → On My iPhone → GKleaner.
  - **A Files folder:** pick a folder in OneDrive, iCloud Drive or another Files location once; each export is copied there.
  - Original files are kept as they are (dates, locations, edits and Live Photo videos). If any item fails to export, nothing is deleted.
- **Temporary photos:** Overview or Clean Up → Take a temporary photo. Choose 1, 7, 30 or 90 days. Photos go to your library and a "GKleaner Temporary" album and are protected until they expire. You get a notification on the expiry day; they then appear under **Expired temporary photos**. Nothing is deleted automatically. Existing photos can be marked temporary from the preview or the ••• menu.
- **Shortcut:** add "Take Temporary Photo" to the Action button (Settings → Action Button → Shortcut → GKleaner) or say "GKleaner temporary photo" to Siri.

**Phase 4 — beyond photos**
- **Storage history:** Overview → Storage history. GKleaner records free space each day you open it, draws a chart (iPhone used, photo library, and a dot for each cleanup), and estimates when the iPhone will be full.
- **App cleanup guide:** Overview or Clean Up → App cleanup guide. iOS doesn't let one app clear another app's cache, so this gives safe steps for 18 common apps and iPhone settings (WhatsApp, Messages, Safari, Chrome, Spotify, TikTok, Teams and more). Each guide says whether you stay signed in. Tap **Start** to note free space, follow the steps, come back and tap **I've finished** to record what was freed.
- **File finder:** Overview or Clean Up → Large files in Files. Add folders (On My iPhone → Downloads, iCloud Drive, OneDrive), then filter by size, age and type and delete. Files deleted here are permanent.
Home Screen widgets are left out for now and may come back later.

Not possible on iPhone: reading other apps' cache sizes, and clearing them directly.

## Sharing with family

A free Apple ID can install GKleaner only on iPhones connected to the Mac, and each install stops opening after 7 days. For family use there are two options:

1. **Free, hands-on:** connect each family iPhone to the Mac and press ⌘R (steps below) every week. Each iPhone needs Developer Mode on. Fine for testing; tiring after a while.
2. **Apple Developer Program (about A$149 a year):** enrol at developer.apple.com/programs. Then:
   - In Xcode, choose your paid team under Signing for the GKleaner target.
   - Product → Archive → Distribute App → TestFlight & App Store → Upload.
   - In App Store Connect (appstoreconnect.apple.com), create the app with the same bundle identifier, open TestFlight, and add family members as testers by email (or create a public link).
   - Family install the free **TestFlight** app and accept the invite. Each build lasts 90 days and updates arrive automatically; no Mac or cable needed.
   - TestFlight needs a privacy policy link only for external testers; the app collects no data, so a one-line policy is enough.
   - The same setup is the path to a public App Store release later.

## Put it on your iPhone without a Mac (Windows)

Xcode 26 needs macOS 15.6 or later. If no suitable Mac is available, follow **BUILD-ON-WINDOWS.md**: GitHub builds the app in the cloud and Sideloadly installs it from your Windows PC with a free Apple ID.

## Put it on your iPhone (Mac with macOS 15.6 or later)

1. **Copy the whole `GKleaner` folder to the Mac** (OneDrive, USB stick or the zip). Keep `GKleaner.xcodeproj` next to the `GKleaner` source folder. If you copied Phase 1 before, replace the old folder completely.
2. **Install Xcode 26** from the Mac App Store if it isn't there already.
3. **Open `GKleaner.xcodeproj`** (double-click it).
4. **Sign in:** Xcode → Settings → Accounts → **+** → Apple ID. A free account works.
5. **Signing:** click the blue **GKleaner** project at the top left → target **GKleaner** → **Signing & Capabilities** → Team: pick your name (Personal Team).
   If Xcode says the bundle identifier is taken: click the blue project → the **GKleaner** project (not a target) → Build Settings → search `GK_BUNDLE_ID` → change `au.gkleaner.app` to something unique, for example `au.yourname.gkleaner`.
6. **Connect your iPhone** to the Mac with a cable. Tap **Trust** on the iPhone.
7. **Turn on Developer Mode** on the iPhone: Settings → Privacy & Security → Developer Mode → On. The iPhone restarts.
8. In Xcode's toolbar, choose your iPhone as the run destination, then press **⌘R** (Product → Run).
9. The first time, the iPhone may block the app. Go to Settings → General → VPN & Device Management → your Apple ID → **Trust**. Then run again.

With a free Apple ID, the app stops opening after **7 days**. Connect to the Mac and press ⌘R again to renew it.

**Test on the real iPhone, not the Simulator.** Apple's scene labels and quality score need the iPhone's Neural Engine and may not work in the Simulator.

## First scan

The first scan after installing Phase 2 checks every photo again (quality, content, similar shots). On a library of about 20,000 items, expect 30–60 minutes. Keep GKleaner open and the iPhone charging. The screen stays on while scanning (you can turn this off in Settings). Later scans only check new or changed photos.

## Tuning (please report back)

The blur, darkness and similar-shot limits are first guesses. After the first scan:
- Open **Blurry, dark and accidental**. If good photos appear, set Settings → Matching → Blurry photos to *Only very blurry*.
- Open **Similar shots**. If different photos are grouped, choose *Almost identical only*; if obvious repeats are missing, choose *Include looser matches*.
- Open **Old reference photos** and check whether wiring, switchboards and damage photos are found. If many are missed, a custom recognition model can be trained in a later phase from 100–200 of your own example photos per category.

Tell Claude what you see and the limits can be adjusted.

## If the build fails

Open the Issue navigator in Xcode (⌘5), copy the red error lines, and paste them to Claude. The code was written on Windows and hasn't been compiled yet, so a few small fixes on the first build are likely.

## Quick test checklist

- [ ] App asks for photo access; choose **Allow Full Access**.
- [ ] Overview shows iPhone storage and scan progress through all five steps.
- [ ] Save the same photo twice: it appears under **Duplicates**.
- [ ] Take 5 quick shots of the same object: they appear under **Similar shots** with one marked Keep.
- [ ] Take a photo in a dark pocket: it appears under **Blurry, dark and accidental**.
- [ ] Photograph a receipt or a switchboard: it gets a matching tag (touch and hold → Preview shows tags and score).
- [ ] Save an image from Messages or WhatsApp: it appears under **Saved images** once it's older than 30 days (or use Custom filter → Saved from another app).
- [ ] Build a custom filter, tap **Save as a Smart Cleanup**, and check it appears under **Your cleanups**.
- [ ] A favourited photo shows a lock and can't be selected.
- [ ] Delete a test screenshot: GKleaner asks, then iOS asks, then it shows the space freed.
- [ ] Swipe review: swipe a few left, one right, one up, tap Undo, then delete the marked ones in one go.
- [ ] The item swiped up appears under **Decide later**.
- [ ] Export to PC: delete a test screenshot with "Export, then delete", connect to the PC, and find it in Apple Devices → Files → GKleaner → Exports.
- [ ] Export to a folder: choose a OneDrive or iCloud Drive folder in Settings and repeat.
- [ ] Take a temporary photo with "1 day". Allow notifications. Next day at 9 am a reminder arrives and the photo is under **Expired temporary photos**.
- [ ] Assign Take Temporary Photo to the Action button and check it opens the camera.
- [ ] Open Storage history on two different days and check a line appears.
- [ ] Follow the WhatsApp or Spotify guide with Start / I've finished and check the freed amount.
- [ ] File finder: add On My iPhone → Downloads, find a large file and delete it.

## Project layout

```
GKleaner.xcodeproj      Xcode project (files in the GKleaner folder are picked up automatically)
Config                  Extra Info.plist entries (the gkleaner:// link)
GKleaner/App            App entry and tabs
GKleaner/Models         Data types, settings, filters and Smart Cleanups
GKleaner/Logic          Protection rules, tagging, scoring, duplicate/similar/burst grouping, formatting
GKleaner/Services       Library scan, image analysis, saving, previews, storage figures, app state
GKleaner/Views          Screens
```
