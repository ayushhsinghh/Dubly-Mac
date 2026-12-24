<p align="center">
  <img src="docs/images/dubly-banner.png" width="100%" alt="Dubly for Mac. A sunset ferry scene with English and Spanish subtitles. Requires macOS 14.2 or later on Apple silicon.">
</p>

<h1 align="center"><a id="top"></a>Dubly for Mac</h1>

<p align="center">
  Listen to videos, podcasts, and live conversations in <strong>51 languages</strong>.<br>
  Translate speech from your Mac menu bar with Google Gemini.
</p>

<p align="center">
  <a href="https://github.com/ayushhsinghh/Dubly-Mac/releases/download/1.0/Dubly-1.0.0-macOS-arm64.dmg"><strong>↓ Download Dubly 1.0 for Mac (Apple silicon)</strong></a> ·
  <a href="https://github.com/ayushhsinghh/Dubly-Mac/releases/latest">Latest release</a>
</p>

<p align="center">
  <a href="#quick-start"><strong>Get started</strong></a> ·
  <a href="#audio-controls">Audio</a> ·
  <a href="#floating-subtitles">Subtitles</a> ·
  <a href="#keyboard-shortcuts">Shortcuts</a> ·
  <a href="#privacy-and-cost">Privacy</a> ·
  <a href="#troubleshooting">Help</a>
</p>

---

### What would you like to listen to?

| Listening to | Try this |
| --- | --- |
| 🎬 **A film** | Turn on **Lower original volume**. Hear the translation over the dialogue and the full soundtrack between phrases. |
| 🎧 **A podcast** | Mute **Original** to hear just the translation. Choose **Original speaker** or one of eight preset voices. |
| 💬 **A language lesson** | Choose **Bilingual** subtitles to compare each phrase with its translation while you listen. |

## Quick start

You'll need **macOS 14.2 or later**, a **Mac with Apple silicon** (M1 or newer), an internet connection, and a [Gemini API key from Google AI Studio](https://aistudio.google.com/apikey).

> [!IMPORTANT]
> Dubly sends the selected audio to Google while translation is active. Google may charge for usage, even during silence. Choose a single app to keep other Mac audio out of the session. [Privacy and cost](#privacy-and-cost)

### 1. Install Dubly

1. Open the [latest GitHub release](https://github.com/ayushhsinghh/Dubly-Mac/releases/latest).
2. Download the `.dmg` file under **Assets**.
3. Open the downloaded file.
4. Drag **Dubly** into **Applications**.
5. Open **Dubly** from Applications.

Look for the waveform icon in the menu bar at the top of your screen. Hover over an icon in Dubly to see its name.

### 2. Add your Gemini API key

1. Click the waveform icon.
2. Open **Settings** with the gear icon if the key field is hidden.
3. Paste your Gemini API key with the clipboard icon or <kbd>⌘</kbd> <kbd>V</kbd>.
4. Click **Save key**.

### 3. Translate your first video

1. Play a video in your browser or video player.
2. Click the refresh arrow beside **Source** in Dubly.
3. Select the app playing the video.
4. Choose the language you want to hear under **Language**.
5. Choose **Original speaker** or a preset under **Voice**.
6. Click **Start translation**.
7. Allow system audio recording if macOS asks.

**Live** appears in the menu bar when Dubly starts listening. Translation begins when Dubly hears speech.

Click **Stop translation** when you finish. To quit Dubly, click the power icon.

## Audio controls

Adjust both volume sliders during playback. Stop translation before changing **Source**, **Language**, **Voice**, or **Noise reduction**.

| Control | What it does |
| --- | --- |
| **Translation** | Adjusts the volume of translated speech. |
| **Original** | Adjusts the volume of the source audio. |
| **Speaker icon** | Mutes or restores the original audio without changing your volume setting. |
| **Lower original volume** | Reduces the original volume while the translation plays. |
| **Noise reduction** | Reduces background noise in the audio Dubly translates. |

## Floating subtitles

Turn on **Floating subtitles**. Choose **Translation only** for a single language or **Bilingual** to see the original speech above the translation.

> [!TIP]
> Try the layout before starting a session. Click the eye icon to preview sample subtitles without sending audio to Google.

| Action | How to do it |
| --- | --- |
| **Move** | Drag the center of the subtitle box to any display. |
| **Resize** | Hover over the box and drag either mint-colored side handle. |
| **Customize** | Click the sliders icon. Adjust **Font size** and **Background opacity**, then click **Done**. |
| **Reset** | Click the target icon to reset position or the double arrow to reset width. Choose **Restore defaults** to reset both and restore the original appearance. |

Dubly remembers the display, position, width, font size, and background opacity. You can adjust them during playback. Changing subtitle modes or switching subtitles on or off briefly reconnects translation.

Subtitles disappear after six seconds without new speech. If the box covers a video control, move it aside. Even a transparent box receives clicks.

## Keyboard shortcuts

Use these shortcuts while another app is open. In **Settings**, you can change the modifier keys or turn off **Global shortcuts**.

| Action | Default shortcut |
| --- | --- |
| Start or stop translation | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>T</kbd> |
| Mute or restore the original audio | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>M</kbd> |
| Show or hide subtitles | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>S</kbd> |
| Raise translation volume | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>↑</kbd> |
| Lower translation volume | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>↓</kbd> |

<kbd>⌥</kbd> Option &nbsp; · &nbsp; <kbd>⌘</kbd> Command

## Privacy and cost

- **Audio sharing.** Google receives audio from the source you select. **All system audio** can include calls, notifications, and other apps. Only share audio you have permission to translate.
- **Storage.** Dubly does not save audio or transcripts on your Mac. It stores your API key in macOS Keychain. To delete the key, open **Settings** and click **Remove**.
- **Usage.** Pausing a video leaves the translation session active. Click **Stop translation** to stop sending audio to Google.

## Troubleshooting

<details>
<summary><strong>Why is my app missing from Source?</strong></summary>

Start playback, then click the refresh arrow beside **Source**. Some browsers play audio through a separate helper. Look for another entry with the browser's name.

</details>

<details>
<summary><strong>Why can I hear only the original audio?</strong></summary>

Check that the selected app is playing speech. Turn up **Translation** and check your internet connection. Some protected videos block audio capture.

</details>

<details>
<summary><strong>How do I allow audio recording after denying permission?</strong></summary>

1. Open **System Settings → Privacy & Security**.
2. Find the screen and system audio recording permissions.
3. Allow Dubly to record system audio.
4. Quit and reopen Dubly.

</details>

<details>
<summary><strong>Why did translation stop when I switched headphones?</strong></summary>

Give Dubly a moment to reconnect. If the sound does not return, stop translation and start it again.

</details>

<details>
<summary><strong>How do I bring subtitles back onto the screen?</strong></summary>

Click the sliders icon beside **Floating subtitles**, then click **Reset position**. The box returns to the bottom center of the display.

</details>

<br>

<p align="center"><a href="#top">↑ Back to top</a></p>
