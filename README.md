# prores-alpha-fix

**Rescue transparent videos that render opaque on Apple Silicon Macs.**

Your ProRes 4444 file has a perfectly good alpha channel. It shows transparency on Windows. On your Mac it renders as a solid white block. This script fixes that in one command.

![Before and after](docs/before-after.png)

---

## The problem

Since **macOS Sonoma 14.4**, the hardware video decoder (VideoToolbox) on Apple Silicon Macs — M1, M2, M3, M4 — silently discards the alpha channel of ProRes 4444 files encoded by FFmpeg. The file is not corrupt. The alpha data is still there. The decoder just refuses to read it.

Because almost every Mac video app delegates decoding to VideoToolbox, the failure is everywhere at once:

| App | Result |
|---|---|
| QuickTime Player | opaque |
| CapCut | opaque |
| Keynote | opaque |
| Final Cut Pro | opaque |
| DaVinci Resolve | opaque |
| Preview | opaque |
| `avconvert` (Apple's own CLI) | opaque, **and bakes the flattening into the output** |

That last row is the trap. Re-encoding on the Mac does not fix the file — it destroys it permanently, because the converter decodes through the broken path before re-encoding. This has been documented since 2024 and is still unresolved.

Windows and Intel Macs are unaffected, which is why the same file works for your collaborators and not for you.

## The fix

Re-encode to **PNG-in-MOV**, a codec macOS decodes in *software*. It never touches the ProRes hardware path, so the bug cannot apply. FFmpeg also decodes the source in software, which is why the alpha survives a round trip that every Mac-native tool destroys.

![How it works](docs/how-it-works.png)

No re-authoring, no re-export from the original project, no DaVinci Resolve install. The pixels are untouched — only the decode route changes.

## Install

Requires [Homebrew](https://brew.sh).

```bash
brew install ffmpeg
git clone https://github.com/YOUR-USERNAME/prores-alpha-fix.git
cd prores-alpha-fix
chmod +x alpha-fix.sh
```

## Usage

```bash
./alpha-fix.sh input.mov
```

You get `input_alpha.mov` next to the original, ready to drop into your editor.

![Terminal output](docs/terminal.png)

**Multiple files at once:**

```bash
./alpha-fix.sh clip1.mov clip2.mov clip3.mov
```

**Downscale to 1080px wide** — PNG-in-MOV is a heavy format, and 4K output runs large:

```bash
./alpha-fix.sh --hd input.mov
```

**No typing:** type `./alpha-fix.sh` followed by a space, then drag your files from Finder into the Terminal window. The paths write themselves.

### Safety checks

The script refuses to waste your time on files it cannot help:

- **Before converting**, it reads the source pixel format and stops if there is no alpha channel to rescue.
- **After converting**, it measures the output's alpha channel and reports `transparency verified` only if it found genuinely transparent pixels. A file that was already flattened gets flagged rather than silently re-encoded.

## Verifying a file yourself

To check whether any video carries real transparency:

```bash
# Is there an alpha channel at all? Look for an "a" in the pixel format
# (yuva444p10le, rgba, argb...) rather than plain yuv420p.
ffprobe -v error -select_streams v:0 -show_entries stream=pix_fmt -of csv=p=0 file.mov

# Is the alpha actually transparent anywhere?
# YMIN of 0 means real transparency. YMIN equal to YMAX means fully opaque.
ffprobe -v error -f lavfi -i "movie=file.mov,alphaextract,signalstats" \
  -show_entries frame_tags=lavfi.signalstats.YMIN,lavfi.signalstats.YMAX \
  -of csv=p=0 -read_intervals "%+#1"
```

A file written by FFmpeg also reports `Lavf` / `Lavc` in its metadata — the signature of the affected encoder:

```bash
ffprobe -v error -show_entries format_tags=encoder -of csv=p=0 file.mov
```

## Trade-offs

PNG-in-MOV is lossless and intraframe, so files are large — expect roughly the same size as the ProRes source, sometimes more. That is the cost of a codec macOS is willing to decode honestly. Use `--hd` when full resolution is not needed.

If you need small files and your target is the web rather than an editor, **WebM/VP9 with alpha** is a better fit and equally immune to this bug. Different tool, different problem.

## Alternatives that do not work

For the record, in case you are about to try them:

- **`avconvert --preset PresetAppleProRes4444LPCM`** — the preset is correct, the tool is not. It decodes through VideoToolbox and writes a fully opaque alpha into the output.
- **CapCut re-export** — same hardware decode path.
- **DaVinci Resolve on Mac** — Blackmagic exposes no "disable hardware decode" toggle on macOS, unlike Windows and Linux. Worth a try; do not count on it.
- **Waiting for Apple** — the bug has been open since 2024.

## License

MIT. See [LICENSE](LICENSE).
