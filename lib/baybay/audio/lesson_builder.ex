defmodule Baybay.Audio.LessonBuilder do
  @moduledoc "Builds an MP3 in a trusted, caller-controlled local directory."
  alias Baybay.Audio.{Assembler, Extractor, Lesson, Narrator}

  def build(%Lesson{} = lesson, output, modules \\ []) do
    extractor = Keyword.get(modules, :extractor, Extractor)
    assembler = Keyword.get(modules, :assembler, Assembler)
    narrator = Keyword.get(modules, :narrator, Narrator)

    dir =
      Path.join(
        Path.dirname(output),
        ".lesson-" <> Base.url_encode64(:crypto.strong_rand_bytes(12))
      )

    with {:ok, lines} <- Lesson.script(lesson),
         :ok <- validate(lesson),
         :ok <- File.mkdir(dir) do
      try do
        with {:ok, clip} <-
               extractor.extract(
                 lesson.source,
                 lesson.start,
                 lesson.duration,
                 Path.join(dir, "clip.wav")
               ),
             {:ok, music} <- assembler.normalize_loudness(clip, Path.join(dir, "music.wav")),
             {:ok, pause} <-
               assembler.generate_silence(lesson.pause_ms / 1000, Path.join(dir, "pause.wav")),
             {:ok, speech} <- narrate(lines, dir, narrator, assembler) do
          assembler.concatenate(Enum.intersperse([music | speech], pause), output)
        end
      after
        File.rm_rf(dir)
      end
    end
  end

  defp validate(%{source: source, pause_ms: ms})
       when is_binary(source) and source != "" and is_integer(ms) and ms > 0, do: :ok

  defp validate(_), do: {:error, :invalid_lesson}

  defp narrate(lines, dir, narrator, assembler) do
    lines
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {{language, text}, index}, {:ok, paths} ->
      base = Path.join(dir, Integer.to_string(index))

      with {:ok, raw} <- narrator.generate(text, language, base <> ".aiff"),
           {:ok, pcm} <- assembler.normalize(raw, base <> ".wav") do
        {:cont, {:ok, [pcm | paths]}}
      else
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, paths} -> {:ok, Enum.reverse(paths)}
      error -> error
    end
  end
end
