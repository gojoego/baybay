defmodule Baybay.Audio.Assembler do
  @moduledoc """
  Prepares local audio files and assembles them into a continuous MP3 lesson using FFmpeg.

  Use trusted source files and a caller-controlled output directory. Paths are local
  filesystem paths. A destination must have an existing parent and must not already
  exist. FFmpeg writes into a private directory created under an application-selected
  staging root. The staging root and destination must be on the same filesystem, with
  hard-link support. See the development guide for configuration and trust assumptions.
  """

  import Bitwise, only: [band: 2]

  require Logger

  @pcm_options ~w(-ar 44100 -ac 2 -c:a pcm_s16le)
  @silence_source "anullsrc=r=44100:cl=stereo"
  @loudness_filter "loudnorm=I=-18:TP=-1.5:LRA=11"
  @mp3_options ~w(-c:a libmp3lame -b:a 192k)
  @pcm_formats %{
    ".wav" => "wav",
    ".aif" => "aiff",
    ".aiff" => "aiff",
    ".aifc" => "aiff",
    ".caf" => "caf"
  }
  @max_duration_us 9_223_372_036_854_775_807
  @microseconds_per_second 1_000_000
  @min_duration_seconds 0.000023

  @type result ::
          {:ok, Path.t()}
          | {:error,
             :invalid_duration
             | :invalid_input_paths
             | :invalid_source_path
             | :invalid_source_files
             | :source_file_not_found
             | :invalid_output_path
             | :unsupported_output_format
             | :output_directory_not_found
             | :output_exists
             | :executable_not_found
             | :invalid_ffmpeg_configuration
             | :invalid_staging_root
             | {:staging_command_failed, pos_integer(), binary()}
             | {:staging_command_start_failed, atom()}
             | {:output_path_error | :output_setup_failed | :output_publish_failed, File.posix()}
             | {:command_start_failed, atom()}
             | {pos_integer(), binary()}}

  # Callbacks are supplied per call so async tests can substitute just their own I/O.
  @type dependencies :: %{
          optional(:regular?) => (Path.t() -> boolean()),
          optional(:dir?) => (Path.t() -> boolean()),
          optional(:lstat) => (Path.t() -> {:ok, File.Stat.t()} | {:error, File.posix()}),
          optional(:ffmpeg_executable) => Path.t() | nil,
          optional(:staging_root) => Path.t() | nil,
          optional(:find_executable) => (binary() -> Path.t() | nil),
          optional(:run_command) => (Path.t(), [binary()], keyword() ->
                                       {binary(), non_neg_integer()}),
          optional(:create_stage) => (Path.t() ->
                                        {:ok, Path.t()}
                                        | {:error, File.posix()}
                                        | {:error,
                                           {:staging_command_failed, pos_integer(), binary()}}
                                        | {:error, {:staging_command_start_failed, atom()}}),
          optional(:publish) => (Path.t(), Path.t() -> :ok | {:error, File.posix()}),
          optional(:cleanup) => (Path.t() -> :ok | {:error, File.posix()})
        }

  @doc """
  Converts the first audio stream to 44.1 kHz stereo signed 16-bit little-endian PCM.
  Supported output extensions are WAV, AIFF (AIF, AIFF and AIFC), and CAF.
  """
  @spec normalize(Path.t(), Path.t()) :: result()
  @spec normalize(Path.t(), Path.t(), dependencies()) :: result()
  def normalize(source_path, output_path, overrides \\ %{}) do
    convert(source_path, output_path, [], dependencies(overrides))
  end

  @doc """
  Generates 44.1 kHz stereo PCM silence for the given positive duration in seconds.
  Durations must be at least 23 microseconds (one sample period rounded up). They
  are rounded to the nearest microsecond, then FFmpeg quantizes them to audio samples.
  Uses the same formats as normalize.
  """
  @spec generate_silence(number(), Path.t()) :: result()
  @spec generate_silence(number(), Path.t(), dependencies()) :: result()
  def generate_silence(duration, output_path, overrides \\ %{}) do
    with {:ok, microseconds} <- duration_us(duration) do
      args =
        ["-f", "lavfi", "-i", @silence_source, "-map", "0:a:0", "-t", "#{microseconds}us"] ++
          @pcm_options

      assemble(args, output_path, @pcm_formats, dependencies(overrides))
    end
  end

  @doc """
  Concatenates the first audio stream of each source in list order and encodes a
  192 kbps MP3. Normalize the inputs to a common sample rate and channel layout first.
  """
  @spec concatenate([Path.t()], Path.t()) :: result()
  @spec concatenate([Path.t()], Path.t(), dependencies()) :: result()
  def concatenate(input_paths, output_path, overrides \\ %{})

  def concatenate(input_paths, output_path, overrides)
      when is_list(input_paths) and length(input_paths) > 0 do
    deps = dependencies(overrides)

    with {:ok, paths} <- local_paths(input_paths),
         :ok <- require_sources(paths, deps, :invalid_source_files) do
      inputs = Enum.flat_map(paths, &file_input/1)
      streams = Enum.map_join(0..(length(paths) - 1), &"[#{&1}:a:0]")
      filter = "#{streams}concat=n=#{length(paths)}:v=0:a=1[audio]"
      args = inputs ++ ["-filter_complex", filter, "-map", "[audio]"] ++ @mp3_options

      assemble(args, output_path, %{".mp3" => "mp3"}, deps)
    end
  end

  def concatenate(_input_paths, _output_path, _overrides), do: {:error, :invalid_input_paths}

  @doc """
  Applies single-pass music loudness normalization to the first audio stream.
  Targets -18 LUFS, -1.5 dBTP and 11 LU, and uses the same PCM formats as normalize.
  """
  @spec normalize_loudness(Path.t(), Path.t()) :: result()
  @spec normalize_loudness(Path.t(), Path.t(), dependencies()) :: result()
  def normalize_loudness(source_path, output_path, overrides \\ %{}) do
    convert(source_path, output_path, ["-af", @loudness_filter], dependencies(overrides))
  end

  defp convert(source_path, output_path, filters, deps) do
    with {:ok, source} <- local_path(source_path, :invalid_source_path),
         :ok <- require_sources([source], deps, :source_file_not_found) do
      args = file_input(source) ++ ["-map", "0:a:0"] ++ filters ++ @pcm_options
      assemble(args, output_path, @pcm_formats, deps)
    end
  end

  defp duration_us(duration)
       when is_integer(duration) and duration > 0 and
              duration <= div(@max_duration_us, @microseconds_per_second),
       do: {:ok, duration * @microseconds_per_second}

  defp duration_us(duration)
       when is_float(duration) and duration >= @min_duration_seconds and
              duration <= @max_duration_us / @microseconds_per_second do
    case round(duration * @microseconds_per_second) do
      microseconds when microseconds <= @max_duration_us -> {:ok, microseconds}
      _overflow -> {:error, :invalid_duration}
    end
  end

  defp duration_us(_duration), do: {:error, :invalid_duration}

  defp local_path(path, error) when is_binary(path) do
    if String.valid?(path) and String.trim(path) != "" and
         not String.contains?(path, <<0>>) and not String.ends_with?(path, "/") do
      {:ok, Path.absname(path)}
    else
      {:error, error}
    end
  end

  defp local_path(_path, error), do: {:error, error}

  defp local_paths(paths) do
    Enum.reduce_while(paths, {:ok, []}, fn path, {:ok, acc} ->
      case local_path(path, :invalid_source_path) do
        {:ok, absolute} -> {:cont, {:ok, [absolute | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, reversed} -> {:ok, Enum.reverse(reversed)}
      error -> error
    end
  end

  defp require_sources(paths, deps, error) do
    if Enum.all?(paths, deps.regular?), do: :ok, else: {:error, error}
  end

  defp file_input(path), do: ["-protocol_whitelist", "file", "-i", path]

  defp assemble(args, output_path, formats, deps) do
    with {:ok, destination} <- local_path(output_path, :invalid_output_path),
         {:ok, format} <- output_format(destination, formats),
         parent = Path.dirname(destination),
         :ok <- require_output_directory(parent, deps),
         :ok <- require_unused_destination(destination, deps),
         {:ok, executable} <- resolve_ffmpeg(deps),
         {:ok, stage} <- setup_stage(deps) do
      try do
        staged_output = Path.join(stage, "audio")

        command_args =
          ~w(-nostdin -n -hide_banner -loglevel error) ++ args ++ ["-f", format, staged_output]

        with :ok <- run_ffmpeg(executable, command_args, deps),
             :ok <- publish(staged_output, destination, deps) do
          {:ok, output_path}
        end
      after
        cleanup_stage(stage, deps)
      end
    end
  end

  defp output_format(destination, formats) do
    case Map.fetch(formats, destination |> Path.extname() |> String.downcase()) do
      {:ok, format} -> {:ok, format}
      :error -> {:error, :unsupported_output_format}
    end
  end

  defp require_output_directory(parent, deps) do
    if deps.dir?.(parent), do: :ok, else: {:error, :output_directory_not_found}
  end

  defp require_unused_destination(destination, deps) do
    case deps.lstat.(destination) do
      {:ok, _stat} -> {:error, :output_exists}
      {:error, :enoent} -> :ok
      {:error, reason} -> {:error, {:output_path_error, reason}}
    end
  end

  defp resolve_ffmpeg(%{ffmpeg_executable: nil, find_executable: find_executable}) do
    absolute_path(find_executable.("ffmpeg"), :executable_not_found)
  end

  defp resolve_ffmpeg(deps) do
    with {:ok, configured} <- absolute_path(deps.ffmpeg_executable, :invalid_ffmpeg_configuration) do
      absolute_path(deps.find_executable.(configured), :invalid_ffmpeg_configuration)
    end
  end

  defp absolute_path(path, error) when is_binary(path) do
    if Path.type(path) == :absolute, do: local_path(path, error), else: {:error, error}
  end

  defp absolute_path(_path, error), do: {:error, error}

  defp setup_stage(deps) do
    staging_root = if is_nil(deps.staging_root), do: System.tmp_dir(), else: deps.staging_root

    with true <- is_binary(staging_root) and Path.type(staging_root) == :absolute,
         {:ok, root} <- local_path(Path.absname(staging_root), :invalid_staging_root) do
      case deps.create_stage.(root) do
        {:ok, stage} -> {:ok, stage}
        {:error, reason} when is_atom(reason) -> {:error, {:output_setup_failed, reason}}
        {:error, _reason} = error -> error
      end
    else
      false -> {:error, :invalid_staging_root}
      {:error, _reason} = error -> error
    end
  end

  defp create_stage(root) do
    with {:ok, %File.Stat{type: :directory, mode: mode}} <- File.stat(root),
         :ok <- check_staging_mode(mode) do
      make_private_stage(root)
    else
      {:ok, _stat} -> {:error, :enotdir}
      {:error, _reason} = error -> error
    end
  end

  defp check_staging_mode(mode) do
    # A writable shared root needs the sticky bit to protect other users' entries.
    if band(mode, 0o022) != 0 and band(mode, 0o1000) == 0,
      do: {:error, :eacces},
      else: :ok
  end

  defp make_private_stage(root) do
    template = Path.join(root, ".baybay-XXXXXXXXXX")

    # BSD and GNU mktemp create with private permissions in the mkdir itself.
    case System.cmd("/usr/bin/mktemp", ["-d", template], stderr_to_stdout: true) do
      {output, 0} -> {:ok, String.replace_suffix(output, "\n", "")}
      {output, status} -> {:error, {:staging_command_failed, status, output}}
    end
  rescue
    error in ErlangError -> {:error, {:staging_command_start_failed, error.original}}
  end

  defp cleanup_stage(stage, deps) do
    case deps.cleanup.(stage) do
      :ok ->
        :ok

      {:error, reason} ->
        Logger.warning(
          "Baybay audio staging cleanup failed for #{inspect(stage)}: #{inspect(reason)}"
        )
    end
  end

  defp remove_stage(stage) do
    case File.rm(Path.join(stage, "audio")) do
      :ok -> File.rmdir(stage)
      {:error, :enoent} -> File.rmdir(stage)
      {:error, _reason} = error -> error
    end
  end

  defp run_ffmpeg(executable, args, deps) do
    case deps.run_command.(executable, args, stderr_to_stdout: true) do
      {_output, 0} -> :ok
      {output, exit_code} -> {:error, {exit_code, output}}
    end
  rescue
    error in ErlangError -> {:error, {:command_start_failed, error.original}}
  end

  defp publish(staged_output, destination, deps) do
    case deps.publish.(staged_output, destination) do
      :ok -> :ok
      {:error, :eexist} -> {:error, :output_exists}
      {:error, reason} -> {:error, {:output_publish_failed, reason}}
    end
  end

  defp dependencies(overrides) do
    config = Application.get_env(:baybay, __MODULE__, [])

    Map.merge(
      %{
        ffmpeg_executable: config[:ffmpeg_executable],
        staging_root: config[:staging_root],
        regular?: &File.regular?/1,
        dir?: &File.dir?/1,
        lstat: &File.lstat/1,
        find_executable: &System.find_executable/1,
        run_command: &System.cmd/3,
        create_stage: &create_stage/1,
        publish: &File.ln/2,
        cleanup: &remove_stage/1
      },
      overrides
    )
  end

  @doc "Creates a private workspace under the configured staging root. Caller owns cleanup."
  def create_workspace, do: setup_stage(dependencies(%{}))
end
