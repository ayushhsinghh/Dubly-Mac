# Dubly for Mac

Listen to videos, podcasts, and other Mac audio in your preferred language. Dubly translates speech as it plays. You can hear the translation on its own, mix it with the original audio, or follow along with floating subtitles.

## What you need

- A Mac with Apple silicon (M1 or newer) running macOS 14.2 or later
- An internet connection
- A [Gemini API key from Google AI Studio](https://aistudio.google.com/apikey) to connect Dubly to Google's translation service

**Privacy and cost**  
Dubly sends the selected audio to Google while translation is active. Google may charge for usage, including during silence. **All system audio** can include notifications, calls, and other apps. Choose a single app to limit what you share. Only translate audio you have permission to share.

Dubly saves your key in macOS Keychain. It does not save audio or transcripts on your Mac. You can delete the key in **Settings** with **Remove**.

## Install and set up

1. Open `Dubly-Mac.dmg`.
2. Drag **Dubly** into **Applications**.
3. Open **Dubly** from Applications.
4. Click the waveform icon in the Mac menu bar.
5. Open **Settings** with the gear icon if the key field is hidden.
6. Paste your Gemini API key with the clipboard icon or **⌘V**.
7. Click **Save key**.

Dubly runs in the menu bar. Hover over an icon to see its name.

## Translate your first video

1. Play a video in your browser or video player.
2. Click the Dubly waveform in the menu bar.
3. Click the refresh arrow next to **Source**.
4. Choose the app playing the video.
5. Select the language you want to hear under **Language**.
6. Choose **Original speaker** or a preset voice under **Voice**.
7. Click **Start translation**.
8. Allow system audio recording if macOS asks.

The menu bar shows **Live** when Dubly starts listening. Translation begins when Dubly hears speech.

Click **Stop translation** when you finish. Stop translation before changing the source, language, voice, or noise reduction. To close Dubly completely, click the power icon.

## Adjust the sound

| To do this | Use this control |
| --- | --- |
| Change the volume of translated speech | **Translation** slider |
| Change the volume of the source audio | **Original** slider |
| Hear only the translation | Speaker icon beside **Original** |
| Automatically lower the original during translated speech | **Lower original volume** |
| Reduce background noise in the audio Dubly translates | **Noise reduction** |

For a movie, try **Lower original volume** first. You can hear the translation over the dialogue while keeping the soundtrack audible between phrases.

## Use floating subtitles

Turn on **Floating subtitles**. Choose **Translation only** to read the translation or **Bilingual** to see the original speech above it.

When translation is off, click the eye icon to preview a sample without sending audio to Google.

- **Move** the subtitle box by dragging its center.
- **Resize** it by hovering over the box and dragging either mint-colored side handle.
- **Change the appearance** with the sliders icon. Adjust **Font size** and **Background opacity**, then click **Done**.
- **Reset** the position or width with the target or double-arrow icon. Choose **Restore defaults** to reset all subtitle settings.

Dubly remembers the display, position, width, font size, and opacity. You can move or resize the box during playback. If the box covers a video control, move it aside. Even a transparent box receives clicks.

Subtitles disappear after six seconds without new speech. Dubly briefly reconnects when you toggle subtitles or change subtitle modes.

## Keyboard shortcuts

These shortcuts work while you use other apps. Open **Settings** to change the modifier keys or turn off **Global shortcuts**.

| Action | Default shortcut |
| --- | --- |
| Start or stop translation | ⌥⌘T |
| Mute or restore the original audio | ⌥⌘M |
| Show or hide subtitles | ⌥⌘S |
| Raise or lower translation volume | ⌥⌘↑ or ⌥⌘↓ |

⌥ means Option. ⌘ means Command.

## Troubleshooting

**My app is missing from Source.**  
Start playback before you refresh the list. Some browsers send sound through a separate helper. Look for another entry with the browser's name.

**I hear the original audio but no translation.**  
Check that the selected app is playing speech. Turn up **Translation** and check your internet connection. Some protected videos block audio capture.

**I denied audio recording permission.**  
Open **System Settings → Privacy & Security**. Find the screen and system audio recording permissions, allow Dubly, and reopen the app.

**Dubly stopped translating after I changed headphones.**  
Give Dubly a moment to reconnect. If the sound does not return, stop translation and start it again.

**My subtitles are off screen.**  
Open the subtitle controls with the sliders icon. Click **Reset position** to return the box to the bottom center of the display.
