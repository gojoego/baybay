defmodule Mix.Tasks.Baybay.GenerateLessonTest do
  use ExUnit.Case, async: true
  alias Mix.Tasks.Baybay.GenerateLesson

  test "shows usage for missing arguments" do
    assert_raise Mix.Error, ~r/LESSON.json OUTPUT.mp3/, fn -> GenerateLesson.run([]) end
  end

  @tag :tmp_dir
  test "reports invalid JSON, missing fields and invalid timing without audio tools", %{
    tmp_dir: dir
  } do
    file = Path.join(dir, "lesson.json")
    output = Path.join(dir, "out.mp3")

    for {data, error} <- [
          {"{", ~r/Invalid JSON/},
          {"{}", ~r/invalid_lesson/},
          {~s({"source":"sample.wav","start":-1,"duration":1,"entries":[{"spanish":"Sol","english":"Sun."}],"translation":"The sun."}),
           ~r/invalid_time_range/}
        ] do
      File.write!(file, data)
      assert_raise Mix.Error, error, fn -> GenerateLesson.run([file, output]) end
      refute File.exists?(output)
    end
  end
end
