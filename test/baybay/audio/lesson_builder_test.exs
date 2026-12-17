defmodule Baybay.Audio.LessonBuilderTest do
  use ExUnit.Case, async: true
  alias Baybay.Audio.{Lesson, LessonBuilder}
  @moduletag :tmp_dir
  @modules [extractor: __MODULE__, assembler: __MODULE__, narrator: __MODULE__]
  @lesson %Lesson{
    source: "sample.wav",
    start: 1,
    duration: 2,
    pause_ms: 250,
    entries: [%{spanish: "Sol", english: "Sun."}],
    translation: "The sun."
  }

  def extract("sample.wav", 1, 2, path) do
    send(self(), {:workspace, Path.dirname(path)})
    write(path, "clip")
  end

  def normalize_loudness(clip, path), do: write(path, "music:" <> File.read!(clip))
  def generate_silence(0.25, path), do: write(path, "|")
  def generate("fail", _, _), do: {:error, :voice_failed}
  def generate(text, language, path), do: write(path, "#{language}:#{text}")
  def normalize(raw, path), do: write(path, File.read!(raw))
  def concatenate(paths, output), do: write(output, Enum.map_join(paths, &File.read!/1))

  defp write(path, text) do
    File.write!(path, text)
    {:ok, path}
  end

  test "assembles normalized segments with pauses and removes intermediates", %{tmp_dir: dir} do
    output = Path.join(dir, "lesson.mp3")
    assert {:ok, ^output} = LessonBuilder.build(@lesson, output, @modules)
    assert File.read!(output) == "music:clip|es:Sol|en:Sun.|en:The sun."
    assert_received {:workspace, workspace}
    refute File.exists?(workspace)
    assert File.ls!(dir) == ["lesson.mp3"]
  end

  test "stops on narration failure and cleans up", %{tmp_dir: dir} do
    lesson = %{@lesson | translation: "fail"}

    assert {:error, :voice_failed} =
             LessonBuilder.build(lesson, Path.join(dir, "lesson.mp3"), @modules)

    assert_received {:workspace, workspace}
    refute File.exists?(workspace)
    assert File.ls!(dir) == []
  end
end
