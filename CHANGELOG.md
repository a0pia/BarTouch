# Changelog

English below; [Türkçe aşağıda ↓](#türkçe)

## Unreleased (after 0.2.0)

### Added

- **Volume mixer tab.** Change the volume of each app separately, like the Windows volume mixer: turn the browser down while Spotify stays loud, or mute a single app. Each app that plays sound gets its own vertical slider, a percentage and a mute button, next to the system volume. An app playing sound right now has a green dot.
  - Levels and mute are remembered per app and applied again when the app plays sound.
  - Works per app, not per browser tab: browsers play every tab through one helper process, which is grouped under the browser.
  - Needs macOS 14.2+ and the *Screen & System Audio Recording* permission. Sound is only re-played at the chosen level; nothing is recorded or saved. Quitting BarTouch restores every app's normal volume.
- **Stopwatch.** Start, pause, laps and reset, with hundredths shown at the display's refresh rate. The lap list marks the fastest lap green and the slowest red. It keeps running when BarTouch restarts.
- **Counter below the notch.** While a timer, Pomodoro or the stopwatch runs, a small counter hangs just below the closed notch. Click it to open the Timer tab.
- **White theme**, replacing Burgundy. A saved Burgundy setting opens as White.

### Changed

- **Timer tab** has three modes: Timer, Pomodoro and Stopwatch. Pomodoro's focus, short break and long break lengths and auto-advance can be changed in the tab.
- The countdown moved from the left of the camera to the counter below the notch.
- **Animations:** the notch grows into the panel in width and height with one spring, and the content scales in from the top. Closing has no overshoot. Cards appear one after another only when the panel opens.
- **Panel look:** a black strip at camera height above a near-black gray body.
- **Smoother rendering:** no full-panel blur during transitions, a backdrop mask that is drawn once instead of on every frame, and 120 Hz on ProMotion displays.

### Fixed

- Tab content no longer grows or spills out of the panel while switching tabs.
- Cards no longer flicker or briefly disappear while you move around the panel or switch tabs.
- The Pomodoro screen no longer overflows on Macs with a taller notch.

---

## Türkçe

## Yayımlanmadı (0.2.0'dan sonra)

### Eklenenler

- **Ses karıştırıcı sekmesi.** Windows'taki ses karıştırıcı gibi her uygulamanın ses düzeyini ayrı ayrı değiştirin: tarayıcının sesini kısıp Spotify'ı yüksek tutun ya da tek bir uygulamayı sessize alın. Ses çalan her uygulamanın sistem sesinin yanında kendi dikey kaydırıcısı, yüzdesi ve sessiz düğmesi var. O an ses çalan uygulamada yeşil bir nokta görünür.
  - Ses düzeyi ve sessiz ayarı uygulama başına kaydedilir; uygulama yeniden ses çalınca tekrar uygulanır.
  - Ayar uygulama başınadır, tarayıcı sekmesi başına değil: tarayıcılar bütün sekmelerin sesini tek bir yardımcı süreçten çalar; bu süreç tarayıcının altında toplanır.
  - macOS 14.2+ ve *Ekran ve Sistem Sesi Kaydı* izni gerekir. Ses yalnızca seçilen düzeyde yeniden çalınır; kaydedilmez, saklanmaz. BarTouch kapanınca bütün uygulamaların sesi eski hâline döner.
- **Kronometre.** Başlat, duraklat, tur ve sıfırla; salise ekranın yenileme hızında gösterilir. Tur listesinde en hızlı tur yeşil, en yavaş tur kırmızı. BarTouch yeniden açılınca kaldığı yerden sürer.
- **Çentiğin altındaki sayaç.** Zamanlayıcı, Pomodoro ya da kronometre çalışırken kapalı çentiğin hemen altında küçük bir sayaç görünür. Tıklayınca Zamanlayıcı sekmesi açılır.
- **Beyaz tema**, Bordo'nun yerine. Kayıtlı Bordo ayarı Beyaz olarak açılır.

### Değişenler

- **Zamanlayıcı sekmesi** üç moda ayrıldı: Zamanlayıcı, Pomodoro ve Kronometre. Pomodoro'nun odak, kısa mola ve uzun mola süreleri ile aşamaların kendiliğinden geçmesi sekmeden değiştirilir.
- Geri sayım kameranın solundan çentiğin altındaki sayaca taşındı.
- **Animasyonlar:** Çentik enine ve boyuna tek bir yayla büyüyerek panele dönüşür, içerik üstten büyüyerek gelir. Kapanırken taşma yok. Kartlar yalnızca panel açılırken sırayla belirir.
- **Panel görünümü:** Kamera hizasında siyah bir şerit, altında siyaha yakın koyu gri gövde.
- **Daha akıcı çizim:** Geçişlerde bütün panele bulanıklık uygulanmıyor, arka plan maskesi her karede değil bir kez çiziliyor ve ProMotion ekranlarda 120 Hz.

### Düzeltilenler

- Sekme değiştirirken içerik büyüyüp panelden taşmıyor.
- Panelde gezinirken ya da sekme değiştirirken kartlar titremiyor, bir an kaybolmuyor.
- Pomodoro ekranı çentiği daha yüksek Mac'lerde taşmıyor.
