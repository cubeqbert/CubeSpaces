# CubeSpaces – step-by-step guide

*[Deutsche Version: ANLEITUNG.md](ANLEITUNG.md) · [Back to the overview](../README.md)*

This guide takes you from the download to your first cube. Allow about ten minutes.

**Contents**

1. [Install](#1-install)
2. [Grant permissions](#2-grant-permissions)
3. [Create desktops](#3-create-desktops)
4. [Set up macOS](#4-set-up-macos)
5. [Your first switch](#5-your-first-switch)
6. [Choose a look](#6-choose-a-look)
7. [Everyday use](#7-everyday-use)
8. [Multiple displays](#8-multiple-displays)
9. [If something doesn't work](#9-if-something-doesnt-work)
10. [Update and remove](#10-update-and-remove)

**⧉** means the CubeSpaces icon in the menu bar.

---

## 1. Install

You need macOS 14 Sonoma or later. Intel Macs and Apple Silicon are both supported.

1. Download `CubeSpaces-<version>.zip` from the **Releases** page.
2. Double-click the ZIP. You get a folder with the app and `Installieren.command` (“install”).
3. **Double-click `Installieren.command`.** macOS blocks it the first time, because CubeSpaces is not
   notarized by Apple.

   **macOS 15 or later:**
   1. Close the warning. Do not move the file to the Trash.
   2. Open System Settings → **Privacy & Security**.
   3. Scroll down to **Security** and click **Open Anyway**.
   4. Confirm, with your password if asked.

   **macOS 14:** right-click `Installieren.command` → **Open** → **Open**.
4. A Terminal window opens. Its messages are in German. When it says *Fertig* (“done”), press
   **Return**.

✅ **Done when** the **⧉** icon appears in the menu bar. On first launch the **Help & Setup** window
opens too. It shows with ✅ and ⚠️ what is still missing.

---

## 2. Grant permissions

CubeSpaces cannot work without these two permissions:

| Permission | Used for |
|---|---|
| Accessibility | switching desktops and taking windows along |
| Screen & System Audio Recording | capturing the pictures for the sides of the cube |

1. System Settings → **Privacy & Security** → **Accessibility** → turn on **CubeSpaces**.
2. Go back → **Screen & System Audio Recording** → turn on **CubeSpaces**.
3. Quit CubeSpaces (**⧉ → Quit CubeSpaces**) and open it again from *Applications*.

The buttons at the bottom of **Help & Setup** open the right pages directly.

The pictures stay on your Mac, CubeSpaces makes no network connections. macOS may still ask from time
to time whether CubeSpaces may keep recording the screen. That is normal.

✅ **Done when** **⧉ → Help & Setup …** says “allowed” for both permissions.

---

## 3. Create desktops

You need at least two desktops. Six desktops in three columns are a good start:

```
1  2  3
4  5  6
```

1. Open **⧉ → Settings …**, tab **Desktops**.
2. Click **Set count …**, enter `6`, then **Apply**. Mission Control opens briefly, that is expected.
3. Under **Columns** choose “3 columns”.
4. If you like, give them names with **Edit desktop names …**, such as *Mail* or *Work*.

✅ **Done when** a click on **⧉** shows the grid with your desktops at the top.

---

## 4. Set up macOS

**Desktop & Dock**

1. Open System Settings → **Desktop & Dock** and scroll all the way down to **Mission Control**.
2. **Turn off “Automatically rearrange Spaces based on most recent use”.** Otherwise macOS keeps
   reordering your desktops.
3. Optional, to get the cube for Dock clicks too: **turn off “When switching to an application, switch
   to a Space with open windows for the application”.**

**Keyboard shortcuts**

1. System Settings → **Keyboard** → **Keyboard Shortcuts…** → **Mission Control** on the left.
2. Expand the **Mission Control** entry on the right.
3. Turn on **“Move left a space”** and **“Move right a space”**.
4. Turn on **“Switch to Desktop 1”** and all that follow. This makes taking windows along faster.
   macOS only lists as many entries as there are desktops, so this step comes after creating them.

✅ **Done when** **Help & Setup** shows no ⚠️ after a click on **Refresh**.

---

## 5. Your first switch

Press **Ctrl + Option + 2**. The cube rotates to desktop 2.

Go back with **Ctrl + Option + Tab** or **Ctrl + Option + 1**.

| Keys | Action |
|---|---|
| Ctrl + Option + Cmd + ← / → | one desktop left or right |
| Ctrl + Option + Cmd + ↑ / ↓ | one row up or down |
| Ctrl + Option + 1 … 9 | go to desktop 1–9 |
| Ctrl + Option + 1, then 0 … 6 | desktop 10–16 (one digit after the other) |
| Ctrl + Option + Tab | back to the last desktop |
| Ctrl + Option + 0 | overview (Esc closes) |
| Ctrl + Option + **Shift** + arrow or digit | take the active window along |

Nothing happens? Go to [If something doesn't work](#9-if-something-doesnt-work).

---

## 6. Choose a look

Everything is under **⧉ → Settings … → Cube**. Changes apply from the next switch.
**Restore defaults** always takes you back to the start.

**Idea 1: quick and simple**

| Setting | Value |
|---|---|
| Shape | Cube (old and new desktop) |
| Transition duration | 0.40 s |
| Zoom out | 35 % |
| Transparency | off |

**Idea 2: glass prism**

![Prism with six desktops](prisma.jpg)

| Setting | Value |
|---|---|
| Shape | Prism: all desktops in a ring (3 desktops or more) |
| Transition duration | 1.10 s |
| Zoom out / Zoom duration | 130 % / 0.90 s |
| Tilt | 25° – view from above |
| Top and bottom caps | desktop picture |
| Transparency | 25 % |
| Glass edges | on |
| Inner walls through the glass | 50 % |
| Floor reflection | on, strength 30 % |

**Idea 3: cube with neighbors**

![Cube with its neighbors from the grid](wuerfel.jpg)

Same as idea 2, but with the shape **Cube with grid neighbors**. The sides show the desktops next to
the current one in the grid.

**Calm or fast?** With **Start: Calm**, CubeSpaces captures first and then moves. The cube starts a
little later but runs more evenly. **Fast** starts right away and may stutter slightly.

---

## 7. Everyday use

- **Take a window along:** click the window, then press Ctrl + Option + Shift + digit.
- **Dock click or Cmd + Tab:** the cube rotates to the app's desktop. The switch from
  [step 4](#4-set-up-macos) must be off.
- **Overview:** Ctrl + Option + 0 shows all desktops, a click switches.
- **Trackpad:** Settings → Control → “Swiping with 3/4 fingers shows the cube”. This feature has not
  been tested much yet.
- **Hot corners and screen edge:** Settings → Control. The pointer has to rest there briefly.
- **Start at login:** Settings → General → “Launch at login”.

---

## 8. Multiple displays

CubeSpaces switches all selected displays at the same time. Choose them under **Settings → Displays**.
An iPad used as an extra display is excluded at first.

The macOS option **“Displays have separate Spaces”** matters here:

| Option | Effect | Good for |
|---|---|---|
| off | one shared set of desktops, windows can span displays | one big cube across displays that sit flush side by side |
| on | every display has its own desktops | single displays, and Macs where the wallpaper turns black after switching |

1. Save your open work first, because the change needs you to log out.
2. Click **Settings → Displays → Turn off … / Turn on …** and choose **Switch and log out**.
3. If macOS asks whether CubeSpaces may control “loginwindow”, please allow it. It is only used for
   logging out.

When turning the option off, CubeSpaces first reduces the extra displays to one desktop each. Windows
move to the remaining desktop, none are lost.

---

## 9. If something doesn't work

Always look at **⧉ → Help & Setup …** first. If there is a ⚠️, fix that before anything else.

| Problem | Solution |
|---|---|
| No ⧉ in the menu bar | Open CubeSpaces from *Applications*. If the menu bar is very full, hide other icons. |
| Shortcuts do nothing | Check the permissions ([step 2](#2-grant-permissions)) and restart CubeSpaces. Another app may be using the same keys. |
| It switches, but without a cube | Allow screen recording and restart CubeSpaces. |
| Dock clicks swipe without the cube | Turn off the Dock option from [step 4](#4-set-up-macos). |
| Desktops are suddenly in a different order | Turn off “Automatically rearrange Spaces …” ([step 4](#4-set-up-macos)). |
| The cube stutters | Set “Start” to **Calm** and choose the highest refresh rate in System Settings → Displays. If that does not help, turn off transparency and reflection. |
| Wallpaper or menu bar turns black | Turn on Settings → Control → **Safe switching via keyboard shortcut**. With a single display, better turn on “Displays have separate Spaces”. |
| Picture briefly offset between two displays | This is normal, macOS draws each display separately. |
| macOS keeps asking for permissions | See below. |

**Reset the permissions:** quit CubeSpaces, open *Terminal* and enter:

```bash
tccutil reset Accessibility de.qbert.CubeSpaces
tccutil reset ScreenCapture de.qbert.CubeSpaces
```

Then open CubeSpaces and repeat [step 2](#2-grant-permissions).

**Report a problem:** open an issue on GitHub and describe what you did and what happened. Your Mac
model, macOS version, number of displays and the log help a lot (**Settings → General → Open log**).
The log is in German and contains, among other things, names of displays and apps, so have a quick
look before you post it publicly.

---

## 10. Update and remove

**Update:** download the new ZIP and run `Installieren.command` again. Your settings are kept, and
normally the permissions too.

**Remove:**

1. If “Launch at login” is on, turn it off in the settings under *General*.
2. **⧉ → Quit CubeSpaces**.
3. Move *CubeSpaces* from *Applications* to the Trash.
4. Delete settings, thumbnails, log and permissions in *Terminal*:

   ```bash
   defaults delete de.qbert.CubeSpaces
   rm -r ~/Library/Application\ Support/CubeSpaces
   rm ~/Library/Logs/CubeSpaces.log
   tccutil reset Accessibility de.qbert.CubeSpaces
   tccutil reset ScreenCapture de.qbert.CubeSpaces
   ```

Your desktops and windows stay as they are. You can change the macOS settings from
[step 4](#4-set-up-macos) back in the same place.
