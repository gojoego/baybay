defmodule Baybay.Audio.Narrator do
  @moduledoc """
  generates narration audio using macOS text-to-speech
  """

  def generate(text, :es, output_path) do
    generate(text, "Paulina", 150, output_path)
  end

  def generate(text, :en, output_path) do
    generate(text, "Samantha", 140, output_path)
  end

  def generate(_text, _language, _output_path) do
    {:error, :unsupported_language}
  end

  @spec generate(binary(), binary(), integer(), binary()) ::
          {:ok, binary()}
          | {:error, :executable_not_found}
          | {:error, {pos_integer(), binary()}}
  def generate(text, voice, rate, output_path) do
    generate(
      text,
      voice,
      rate,
      output_path,
      &File.exists?/1,
      fn _command, args, opts ->
        System.cmd("/usr/bin/say", args, opts)
      end
    )
  end

  def generate(text, voice, rate, output_path, exists?, run_command) do
    args = [
      "-v",
      voice,
      "-r",
      Integer.to_string(rate),
      "-o",
      output_path,
      text
    ]

    with true <- exists?.("/usr/bin/say"),
         {_output, 0} <- run_command.("/usr/bin/say", args, stderr_to_stdout: true) do
      {:ok, output_path}
    else
      false ->
        {:error, :executable_not_found}

      {output, exit_code} ->
        {:error, {exit_code, output}}
    end
  end
end
