defmodule Baybay.Audio.NarratorTest do
  use ExUnit.Case, async: true

  alias Baybay.Audio.Narrator

  test "returns an error for unsupported languages" do
    assert Narrator.generate("Bonjour", :fr, "test.aiff") ==
             {:error, :unsupported_language}
  end

  test "returns the output path when narration succeeds" do
    exists? = fn _path -> true end
    run_command = fn _command, _args, _opts -> {"", 0} end

    assert Narrator.generate(
             "Pueblo",
             "Paulina",
             150,
             "test.aiff",
             exists?,
             run_command
           ) == {:ok, "test.aiff"}
  end

  test "returns an error when the executable is missing" do
    exists? = fn _path -> false end

    run_command = fn _command, _args, _opts ->
      flunk("Command should not execute")
    end

    assert Narrator.generate(
             "Pueblo",
             "Paulina",
             150,
             "test.aiff",
             exists?,
             run_command
           ) == {:error, :executable_not_found}
  end

  test "returns an error when the command fails" do
    exists? = fn _path -> true end

    run_command = fn _command, _args, _opts ->
      {"Voice not found", 1}
    end

    assert Narrator.generate(
             "Pueblo",
             "InvalidVoice",
             150,
             "test.aiff",
             exists?,
             run_command
           ) == {:error, {1, "Voice not found"}}
  end
end
