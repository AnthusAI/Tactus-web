# Tactus Videos (VideoML)

This folder is a VideoML-first video pipeline inside `Tactus-web/`. The canonical video sources live in `content/*.vml`.

## Quick Start

### One-time setup: build the VideoML CLI

`vml` lives in two AnthusAI repos that must sit side by side, because
videoml-cli depends on `file:../toolchain`:

```bash
mkdir -p ~/Projects/videoml && cd ~/Projects/videoml
git clone https://github.com/AnthusAI/videoml-toolchain.git toolchain
git clone https://github.com/AnthusAI/videoml-cli.git
(cd toolchain && npm install && npm run build)
(cd videoml-cli && npm install && npm run build)
```

### Configure the narration provider

The videos use OpenAI TTS (`gpt-4o-mini-tts`, voice `echo`). Put the key in
`videos/.babulus/config.yml`, which is gitignored (see `.babulus/config.example.yml`):

```yaml
tts:
  default_provider: openai
providers:
  openai:
    api_key: "sk-..."
    model: "gpt-4o-mini-tts"
    voice: "echo"
```

An `OPENAI_API_KEY` environment variable takes precedence over the config file.
If your shell exports a stale key, run generation with it unset
(`env -u OPENAI_API_KEY npm run vml:generate`) or requests fail with 401.
If no key is found at all, the toolchain silently falls back to the dry-run
provider and writes silent WAVs. Don't commit those.

### Generate and render

`vml` needs Node 22 or later (it fails to load `gsap` on Node 20). The website build
itself needs Node 20, so switch versions between the two.

```bash
# From this folder:
export VIDEOML_CLI="$HOME/Projects/videoml/videoml-cli/bin/vml.js"
export BABULUS_BUNDLE="$HOME/Projects/Babulus/public/babulus-standard.js"

# Generate timelines + scripts from VML (synthesizes only lines whose text changed)
npm run vml:generate        # or, from the repo root: npm run babulus

# Render MP4s to out/
npm run vml:render:all
```

Reusing tracked takes depends on the cache manifests in `.videoml/out/`, which are
gitignored. On a fresh checkout, the generator re-synthesizes every line unless
that cache is restored.

## Project Structure

```
videos/
├── content/                      # One .vml per video (canonical source)
├── src/
│   ├── components/               # Custom React components used by VML
│   └── videos/                   # Generated script/timeline JSON outputs
├── public/
│   ├── browser-components.js     # Custom component bundle for renderer
│   └── videoml/                  # Provider segment cache (tracked) + local artifacts (ignored)
├── out/                          # Rendered MP4s (git-ignored)
└── package.json
```

## VideoML Pipeline

### Generate

`vml generate` reads `content/*.vml` and writes:

- `src/videos/<video>/<video>.script.json`
- `src/videos/<video>/<video>.timeline.json`

### Render

`vml render` uses:

- **Standard components** via `BABULUS_BUNDLE`
- **Custom components** via `public/browser-components.js`

Outputs:

- Frames: `out/frames/<video>/`
- MP4: `out/<video>.mp4`

## Audio Asset Policy

We **track provider-generated segment WAVs** (OpenAI / ElevenLabs / AWS) and ignore everything else.

Tracked:

- `public/videoml/**/env/**/segments/*--tts--*.wav`
- `public/videoml/**/env/**/segments/*--sfx--*.wav`

Ignored:

- `public/videoml/*.wav` (final mixes)
- `public/videoml/**/env/**/runs/**`
- `public/videoml/**/env/**/usage*.json`
- `public/videoml/**/env/**/manifest.json`
- `public/videoml/**/env/**/music/**`
- `public/videoml/**/env/**/segments/silence-*.wav`
