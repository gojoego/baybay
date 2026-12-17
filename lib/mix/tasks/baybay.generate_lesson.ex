defmodule Mix.Tasks.Baybay.GenerateLesson do
  use Mix.Task
  alias Baybay.Audio.{Lesson, LessonBuilder}

  @shortdoc "Generate a local audio lesson from JSON"
  @usage "mix baybay.generate_lesson LESSON.json OUTPUT.mp3"
  @moduledoc """
  Run `#{@usage}` with trusted local files. See docs/DEVELOPMENT.md.
  """
  @requirements ["app.config"]

  @impl true
  def run([file, output]) do
    with {:ok, data} <- File.read(Path.expand(file)),
         {:ok, json} <- Jason.decode(data),
         {:ok, lesson} <- parse(json),
         {:ok, path} <- LessonBuilder.build(lesson, Path.expand(output)) do
      Mix.shell().info("Generated lesson at #{path}")
    else
      {:error, %Jason.DecodeError{}} -> Mix.raise("Invalid JSON in #{file}")
      {:error, reason} -> Mix.raise("Cannot generate #{output} from #{file}: #{inspect(reason)}")
    end
  end

  def run(_), do: Mix.raise("Usage: #{@usage}")

  defp parse(
         %{
           "source" => source,
           "start" => start,
           "duration" => duration,
           "entries" => entries,
           "translation" => translation
         } = json
       )
       when is_binary(source) and source != "" and is_list(entries) do
    {:ok,
     %Lesson{
       source: Path.expand(source),
       start: start,
       duration: duration,
       entries: Enum.map(entries, &entry/1),
       translation: translation,
       pause_ms: Map.get(json, "pause_ms", 500)
     }}
  end

  defp parse(_), do: {:error, :invalid_lesson}

  defp entry(%{"spanish" => spanish, "english" => english} = item),
    do: %{spanish: spanish, english: english, grammar: item["grammar"]}

  defp entry(_), do: nil
end
