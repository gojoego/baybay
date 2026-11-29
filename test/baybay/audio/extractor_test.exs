defmodule Baybay.Audio.ExtractorTest do
  use ExUnit.Case, async: true

  alias Baybay.Audio.Extractor

  test "rejects a negative start time" do
    assert Extractor.extract("source.mp3", -1, 9, "output.wav") ==
             {:error, :invalid_time_range}
  end

  test "rejects a zero duration" do
    assert Extractor.extract("source.mp3", 14, 0, "output.wav") ==
             {:error, :invalid_time_range}
  end

  test "rejects a non-numeric start time" do
    assert Extractor.extract("source.mp3", "fourteen", 9, "output.wav") ==
             {:error, :invalid_time_range}
  end

  test "successfully extracts an audio segment" do
    exists? = fn _path -> true end
    regular? = fn _path -> true end

    run_command = fn _command, _args, _opts ->
      {"", 0}
    end

    assert Extractor.extract(
             "source.mp3",
             14,
             9,
             "output.wav",
             exists?,
             regular?,
             run_command
           ) == {:ok, "output.wav"}
  end

  test "returns an error when FFmpeg is missing" do
    exists? = fn _path -> false end
    regular? = fn _path -> flunk("Should not check source") end

    run_command = fn _command, _args, _opts ->
      flunk("Should not execute FFmpeg")
    end

    assert Extractor.extract(
             "source.mp3",
             14,
             9,
             "output.wav",
             exists?,
             regular?,
             run_command
           ) == {:error, :executable_not_found}
  end

  test "returns an error when the source file is missing" do
    exists? = fn _path -> true end
    regular? = fn _path -> false end

    run_command = fn _command, _args, _opts ->
      flunk("Should not execute FFmpeg")
    end

    assert Extractor.extract(
             "source.mp3",
             14,
             9,
             "output.wav",
             exists?,
             regular?,
             run_command
           ) == {:error, :source_file_not_found}
  end

  test "returns an error when FFmpeg fails" do
    exists? = fn _path -> true end
    regular? = fn _path -> true end

    run_command = fn _command, _args, _opts ->
      {"Invalid audio format", 1}
    end

    assert Extractor.extract(
             "source.mp3",
             14,
             9,
             "output.wav",
             exists?,
             regular?,
             run_command
           ) == {:error, {1, "Invalid audio format"}}
  end
end
