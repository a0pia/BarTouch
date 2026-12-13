<p align="center">
  <img src="assets/promo.png" alt="BarTouch — your MacBook notch, turned into a fluid control center" width="100%">
</p>

# BarTouch

**BarTouch turns the MacBook notch into a fluid, animated control center.** Hover over the notch (or click it) and a panel flows out of it with your calendar, music, clipboard, files, timers and system controls. When it's closed, the notch still works for you: a liquid volume bar, the song that's playing, a countdown, or a heads-up before your next meeting.

English is the default language. Türkçe can be selected in Settings. [Türkçe açıklama aşağıda ↓](#türkçe)

What's new: see [CHANGELOG.md](CHANGELOG.md).

## Features

| | |
|---|---|
| **Liquid volume & brightness HUD** | Change the volume, screen brightness or keyboard light and a GPU-rendered liquid bar flows out of the notch. Two-finger swipe sideways (or use the mouse wheel) over the notch to change the volume, or drag the bar. |
| **File shelf** | Drag files onto the notch to park them, then drag them out into any window later or send them with AirDrop. |
| **Calendar** | Month view with event dots, your next events with a *Join* button for Zoom / Meet / Teams links, and a reminder in the notch a few minutes before a meeting. |
| **Timer, Pomodoro & stopwatch** | Three modes in one tab: quick timers, Pomodoro cycles with adjustable focus and break lengths, and a stopwatch with laps. While one is running, a small counter hangs just below the notch; click it to open the tab. |
| **Volume mixer** | Set the volume of each app separately, like the Windows volume mixer: turn the browser down while Spotify stays loud, or mute one app. Levels are remembered per app. Works per app, not per browser tab, because browsers play every tab through one process. Requires macOS 14.2+. |
| **Media** | Spotify and Apple Music controls with album-art colors, a live “now playing” strip beside the notch. |
| **Clipboard history** | The last 40 texts, images and files you copied, with search and rich text; pin items, or hide them (hidden items are never written to disk). Pause history or exclude apps in Settings. |
| **Tools** | Dark mode, stay awake, hide desktop icons, Focus (via Shortcuts), on-demand CPU / GPU / memory / network stats, and a screen color picker that copies HEX codes. |
| **Mirror** | A quick camera check before a call. The camera only runs while the tab is open (hidden by default). |
| **Live wallpaper** | Play a video as your desktop wallpaper; pauses on battery, in Low Power Mode and when the desktop is covered. |
| **Apps, sound & Bluetooth** | Pinned app launcher, output device and keyboard backlight controls, connect paired Bluetooth devices. |
| **Settings in the notch** | The panel stretches down to show settings: themes (Blue, White, Ocean, Violet, Emerald, Amber), panel opacity, animation level, hover or click to open, visible tabs, language and more. |

## Screenshots

<p align="center">
  <img src="assets/screenshot-closed.png" alt="Closed notch: now playing strip, timer, liquid volume HUD and meeting reminder" width="100%">
</p>

| | |
|---|---|
| <img src="assets/screenshot-timer.png" alt="Timer and Pomodoro tab"> | <img src="assets/screenshot-tools.png" alt="Tools tab: quick settings, system stats, color picker"> |
| <img src="assets/screenshot-shelf.png" alt="File shelf tab"> | <img src="assets/screenshot-settings.png" alt="Settings inside the notch"> |

### Under the hood

- **SwiftUI + AppKit**, no third-party dependencies, built with Swift Package Manager (Command Line Tools are enough, Xcode is not required).
- **Metal shaders compiled at runtime** for the liquid drop and volume bar (signed-distance-field metaballs at the display's refresh rate). This way the GPU effects work without Xcode's `metal` compiler.
- **Liquid Glass** tab selection on macOS 26, `MeshGradient`, `TextRenderer` glyph animations and new SF Symbol effects on macOS 15+, with fallbacks for macOS 14.
- **Core Audio process taps** for the volume mixer: an app's sound is captured, its original output muted, and played back at the chosen level. Closing BarTouch restores every app's normal volume.
- Respects *Reduce Motion* and Low Power Mode; continuous animations run on Core Animation instead of redrawing SwiftUI views every frame.

## Requirements

- A Mac with macOS 14 Sonoma or later. A notch is optional: without one, BarTouch shows a small notch-shaped panel at the top of the screen.
- Swift 5.10+ (Xcode Command Line Tools).

## Build & run

```sh
git clone https://github.com/a0pia/BarTouch.git
cd BarTouch
./make-signing-cert.sh   # optional, once: keeps macOS permissions across rebuilds
./build.sh run           # builds build/BarTouch.app and launches it
```

BarTouch runs as an agent app with no Dock icon. Quit it with the power button in the panel.

## Permissions

Each permission is requested only when you first use the feature that needs it.

| Feature | Permission |
|---|---|
| Spotify controls, Dark mode toggle | Automation (Spotify, System Events) |
| Calendar | Calendars |
| Mirror | Camera |
| Bluetooth tab | Bluetooth |
| Volume mixer | Screen & System Audio Recording (the app's sound is only re-played at the chosen level, never recorded or saved) |

**Old LiveWallpaper app:** the live wallpaper is now built into BarTouch. If you installed the standalone LiveWallpaper app, remove it so you don't get two video windows on the desktop.

**Focus toggle:** macOS has no public API to switch Focus. The Focus button runs a shortcut named **`BarTouch Focus`**. Create it once in the Shortcuts app with the *Set Focus* action set to *Toggle*.

## Shortcuts

| Shortcut | Action |
|---|---|
| ⌃⌥N | Open or close the panel (global; turn off in Settings) |
| ⌃⌥V | Open the clipboard tab (global) |
| Esc, ⌘1…⌘9, ←/→ | Close, jump to a tab, previous/next tab (when the panel was opened with a shortcut or a text field has focus) |

## Development

```
swift build          # debug build
swift test           # unit tests (Swift Testing)
./build.sh run       # build, sign and launch BarTouch.app
./build.sh dist      # universal, hardened-runtime zip; set SIGN_IDENTITY and NOTARY_PROFILE to notarize
```

With only the Command Line Tools installed, `swift test` sometimes can't find the testing macro plugin. Pass it explicitly:
`swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`.
`@State` doesn't compile with the Command Line Tools (its macro plugin is missing), which is why views use `ViewFlag` (an `ObservableObject`) for local state.

## Project layout

```
Sources/BarTouch/
  NotchController.swift      panel window, mouse tracking, gestures
  NotchViewModel.swift       state, tabs, notch notifications
  Services/                  audio, calendar, clipboard, shelf, timer, settings, stats…
  Views/                     SwiftUI views, Metal effects (LiquidMetal.swift), flat controls
Resources/                   Info.plist, app icon
Tests/                       unit tests (swift test)
```

---

## Türkçe

**BarTouch, MacBook'un çentiğini akıcı animasyonlu bir kontrol merkezine dönüştürür.** Fareyi çentikte bekletin (ya da tıklayın): takviminiz, müziğiniz, panonuz, dosyalarınız, zamanlayıcılarınız ve sistem denetimleriniz çentikten akan bir panelde açılır. Panel kapalıyken de çentik çalışır: sıvı gibi akan ses göstergesi, çalan şarkı, geri sayım ya da toplantıdan önce hatırlatma.

Varsayılan dil İngilizcedir; **Türkçe, Ayarlar › Genel › Dil** bölümünden seçilir (ya da "Sistem" seçilirse macOS dili Türkçeyse Türkçe açılır).

**Öne çıkanlar**
- **Sıvı ses/parlaklık göstergesi:** GPU'da çizilen sıvı çubuk; çentik üzerinde iki parmakla yana kaydırarak ya da çubuğu sürükleyerek ses ayarı.
- **Dosya rafı:** Dosyaları çentiğe sürükleyip bırakın, sonra başka pencereye sürükleyin ya da AirDrop ile gönderin.
- **Takvim:** Aylık görünüm, sıradaki etkinlikler, toplantı bağlantısı için *Katıl* düğmesi ve toplantıdan önce çentikte uyarı.
- **Zamanlayıcı, Pomodoro ve kronometre:** Tek sekmede üç mod; Pomodoro'da odak ve mola süreleri ayarlanır, kronometre tur kaydeder. Biri çalışırken çentiğin hemen altında küçük bir sayaç görünür; tıklayınca sekme açılır.
- **Ses karıştırıcı:** Windows'taki gibi her uygulamanın sesini ayrı ayarlayın; tarayıcıyı kısıp Spotify'ı yüksek tutun ya da bir uygulamayı sessize alın. Ayar uygulama başınadır (tarayıcı sekmeleri ayrı ayarlanamaz). macOS 14.2+ ve "Ekran ve Sistem Sesi Kaydı" izni gerekir; ses kaydedilmez, yalnızca seçilen düzeyde yeniden çalınır.
- **Medya, pano geçmişi, araçlar** (karanlık mod, uyanık tut, masaüstü simgeleri, Odak, isteğe bağlı sistem durumu, renk seçici), **ayna**, **canlı duvar kağıdı**, **uygulamalar, ses ve Bluetooth**.
- **Ayarlar çentikte:** Panel aşağı doğru uzar; tema, opaklık, animasyon yoğunluğu, açılış şekli, sekmeler ve dil.

**Yenilikler:** [CHANGELOG.md](CHANGELOG.md) dosyasının Türkçe bölümünde.

**Ekran görüntüleri** yukarıdaki *Screenshots* bölümünde.

**Derleme**

```sh
./make-signing-cert.sh   # isteğe bağlı, bir kez: izinlerin her derlemede yeniden sorulmasını önler
./build.sh run
```

**Odak düğmesi:** Kısayollar uygulamasında **`BarTouch Focus`** adlı, *Odak'ı Ayarla* eylemi *Aç/Kapat* olan bir kısayol oluşturun.

---

## What's new · Yenilikler

Added since 0.2.0; the full list is in [CHANGELOG.md](CHANGELOG.md). · 0.2.0'dan sonra eklenenler; tam liste [CHANGELOG.md](CHANGELOG.md) dosyasında.

**Volume mixer · Ses karıştırıcı:** Set each app's volume on its own: turn the browser down while Spotify stays loud, or mute one app. · Her uygulamanın ses düzeyini ayrı değiştirin: tarayıcıyı kısıp Spotify'ı yüksek tutun ya da bir uygulamayı sessize alın.

<p align="center">
  <img src="assets/whatsnew-mixer.png" alt="Volume mixer tab: system volume and a slider with a mute button for each app" width="100%">
</p>

**Pomodoro, stopwatch and the counter below the notch · Pomodoro, kronometre ve çentiğin altındaki sayaç:** Focus and break lengths are set in the tab; the stopwatch keeps laps; whatever is running stays visible under the camera. · Odak ve mola süreleri sekmeden ayarlanır; kronometre tur kaydeder; çalışan sayaç kameranın altında görünür.

| | |
|---|---|
| <img src="assets/whatsnew-pomodoro.png" alt="Pomodoro mode with rounds and adjustable focus and break lengths"> | <img src="assets/whatsnew-stopwatch.png" alt="Stopwatch mode with laps, the fastest in green and the slowest in red"> |

<p align="center">
  <img src="assets/whatsnew-counter.png" alt="A small counter hanging below the closed notch" width="100%">
</p>
