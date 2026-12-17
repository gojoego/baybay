defmodule Baybay.Audio.LessonTest do
  use ExUnit.Case, async: true
  alias Baybay.Audio.Lesson

  @lesson %Lesson{
    source: "sample.wav",
    start: 0,
    duration: 3,
    entries: [
      %{spanish: "Leo", english: "I read.", grammar: "First person singular of leer."},
      %{spanish: "en casa", english: "At home."}
    ],
    translation: "I read at home."
  }

  test "keeps optional grammar with its expression and ends with the translation" do
    assert @lesson.pause_ms == 500

    assert Lesson.script(@lesson) ==
             {:ok,
              [
                es: "Leo",
                en: "I read.",
                en: "First person singular of leer.",
                es: "en casa",
                en: "At home.",
                en: "I read at home."
              ]}
  end

  test "rejects empty or incomplete scripts" do
    for entries <- [[], [%{spanish: "Leo"}], [%{spanish: "Leo", english: " "}]] do
      assert {:error, :invalid_script} = Lesson.script(%{@lesson | entries: entries})
    end
  end
end
