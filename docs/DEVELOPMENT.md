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
mix sobelow --exit --skip
mix hex.audit
```

## Audio assembly

Install FFmpeg for local audio work (for example, `brew install ffmpeg` on macOS).
Assembler also uses the system `/usr/bin/mktemp` on macOS and Linux. The ExUnit suite
substitutes FFmpeg and needs no audio assets. Its filesystem tests exercise the
system staging and publication operations.

Assembler resolves FFmpeg from the application's PATH by default. Use PATH
directories controlled by the operator. To configure an executable explicitly or
choose a staging root, set these application options in your local runtime config.
The example paths must be replaced with absolute paths on your machine.

```elixir
config :baybay, Baybay.Audio.Assembler,
  ffmpeg_executable: "/path/to/trusted/bin/ffmpeg",
  staging_root: "/path/to/private/staging"
```

An invalid configured executable is an error. Use an operator-owned location for the
binary and any symlink targets. With FFmpeg installed through Homebrew, include the
Homebrew binary directory on PATH or set the installed executable's absolute path.

Pass trusted local audio sources and choose unused destinations in directories you
control. Use WAV, AIFF or CAF for 44.1 kHz stereo PCM intermediates and MP3 for the
192 kbps lesson. Apply the single-pass music loudness filter to the desired segments,
then concatenate compatible PCM files in lesson order.

The staging root defaults to Elixir's system temp lookup, which uses the operator's
temp environment and can fall back to the working directory. If you configure a root, create it first and use a private directory owned by the account
running Baybay. A system temp root shared with other users must enforce ownership of
directory entries, such as a sticky-bit `/tmp`. Assembler rejects staging roots
with group or other write permission and no sticky bit. It does not verify
ownership or inspect permissions on ancestors. Keep the root and destination
ancestors stable, including the targets of any symlink components. Assembler does
not enforce containment or defend against concurrent replacement of ancestor
directories by another process with write access.

`mktemp` creates a private per-encode directory with no group or other permissions
at creation. FFmpeg writes there and Assembler publishes the completed file using
a hard link. An existing destination or dangling symlink is preserved, including
one created during an encode. The staging root and destination must be on the same
filesystem with hard-link support. A cross-device error (`:exdev`) requires a staging
root on the destination filesystem. Cleanup removes only the expected staged file
and the empty stage directory. Unexpected files remain in place and cleanup failures
are logged without changing the encode or publication result.

Keep source recordings, narration and generated output outside the repository, for
example under `/tmp/baybay-audio/`.

## Reviewed Sobelow exceptions

CI fails on all unreviewed findings, including Low confidence. The three
fingerprints in `.sobelow-skips` apply to the trusted-local Assembler workflow.

- `45838B3` covers the FFmpeg runner. Its executable comes from operator configuration
  or PATH. Audio inputs are passed as separate arguments without a shell. The operator
  must control the executable and its lookup directories.
- `1933CE6` covers both arguments to hard-link publication. The staged source is
  the expected file in a private directory. Publication refuses to replace an
  existing destination. The caller selects the destination and must control its
  directory and ancestors.
- `4593909` covers removal of the expected staged file. Cleanup only unlinks the
  fixed `audio` entry in the private stage and removes the stage if it is empty.

These exceptions depend on trusted local files and stable directories. Reassess
them before accepting untrusted paths or audio inputs, changing the filesystem
operations, or running in a directory another principal can modify.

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

## Generate a local audio lesson

On macOS, install the Paulina and Samantha voices and Homebrew FFmpeg at
`/opt/homebrew/bin/ffmpeg` (required by Extractor). Keep local assets outside Git.
Use the same filesystem for system temp, Assembler staging and output.

Try the original spoken example from the repository root with fresh filenames.

```sh
mkdir -p ~/baybay-assets/{source,lessons,output}
test ! -e ~/baybay-assets/source/example.aiff && say -v Paulina -r 150 -o ~/baybay-assets/source/example.aiff 'Leo en casa.'
mix baybay.generate_lesson docs/example-lesson.json ~/baybay-assets/output/example.mp3
afplay ~/baybay-assets/output/example.mp3
```

Copy [the example](example-lesson.json) to your lessons directory and edit it
for a trusted local recording. Source paths support ~ and resolve relative to
the current working directory. Specify start and duration in seconds. Use
ordered entries with Spanish text, English translation including context,
and optional grammar. The full English translation plays last. A positive
integer pause_ms (default 500) separates segments. Use a fresh MP3 path
in an existing directory for each run. Inspect the result with
`ffprobe -hide_banner ~/baybay-assets/output/example.mp3`.
