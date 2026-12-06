# Development

## Prerequisites

- Elixir
- Erlang/OTP
- Phoenix
- PostgreSQL
- Git

## Installation

Install Elixir on macOS:

```bash
brew install elixir
mix local.hex
mix local.rebar
mix archive.install hex phx_new
```

## Application Setup

After Phoenix initialization and local database configuration:

```bash
mix setup
```

## Start Application

```bash
mix phx.server
```

Local URL: http://localhost:4001

## Interactive Development

```bash
iex -S mix phx.server
```

## Database

```bash
mix ecto.create
mix ecto.migrate
mix ecto.rollback
```

## Verification

```bash
mix format
mix format --check-formatted
mix compile --warnings-as-errors
mix test
mix sobelow --exit
mix hex.audit
```

## Audio assembly

Install FFmpeg for local audio work (for example, `brew install ffmpeg` on macOS).
Assembler looks on PATH first and falls back to the Apple Silicon Homebrew path.
The ExUnit suite substitutes the external process and needs no audio assets or FFmpeg.

Pass trusted local source files and choose unused output paths in a directory you control.
Use WAV, AIFF or CAF for 44.1 kHz stereo PCM intermediates and MP3 for the 192 kbps
assembled lesson. Apply the single-pass music loudness filter to the desired segments,
then concatenate compatible PCM files in lesson order. Assembler stages each encode
under its output directory and uses a hard link to publish the result without replacing
an existing entry. Choose a new output path for reruns.

Keep source recordings, narration and generated output outside the repository, for
example under `/tmp/baybay-audio/`.

## Dependencies

```bash
mix deps.get
```

## Configuration

- Store secrets outside version control.
- Use a dedicated local development database.
- Document required environment variables as integrations are introduced.

## Deployment

Production deployment instructions are pending.