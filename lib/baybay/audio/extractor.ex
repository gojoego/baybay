defmodule Baybay.Audio.Extractor do
  @moduledoc """
  Extracts audio segments from source audio files using FFmpeg.
  """

  def extract(source_path, start_time, duration, output_path) do
    extract(
      source_path,
      start_time,
      duration,
      output_path,
      &File.exists?/1,
      &File.regular?/1,
      fn _command, args, opts ->
        System.cmd("/opt/homebrew/bin/ffmpeg", args, opts)
      end
    )
  end

  def extract(
        source_path,
        start_time,
        duration,
        output_path,
        exists?,
        regular?,
        run_command
      )
      when is_number(start_time) and start_time >= 0 and
             is_number(duration) and duration > 0 do
    args = [
      "-y",
      "-ss",
      to_string(start_time),
      "-i",
      source_path,
      "-t",
      to_string(duration),
      "-vn",
      output_path
    ]

    with {:ffmpeg, true} <-
           {:ffmpeg, exists?.("/opt/homebrew/bin/ffmpeg")},
         {:source, true} <-
           {:source, regular?.(source_path)},
         {_output, 0} <-
           run_command.("/opt/homebrew/bin/ffmpeg", args, stderr_to_stdout: true) do
      {:ok, output_path}
    else
      {:ffmpeg, false} ->
        {:error, :executable_not_found}

      {:source, false} ->
        {:error, :source_file_not_found}

      {output, exit_code} ->
        {:error, {exit_code, output}}
    end
  end

  def extract(
        _source_path,
        _start_time,
        _duration,
        _output_path,
        _exists?,
        _regular?,
        _run_command
      ) do
    {:error, :invalid_time_range}
  end
end
