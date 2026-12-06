defmodule Baybay.Audio.AssemblerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Baybay.Audio.Assembler

  @executable "/test/bin/ffmpeg"
  @source "fixtures/-a; track.mp3"
  @wav "scratch/lesson.wav"
  @mp3 "scratch/lesson.mp3"
  @stage "/scratch/.baybay-stage"
  @staged "/scratch/.baybay-stage/audio"
  @pcm ~w(-ar 44100 -ac 2 -c:a pcm_s16le)

  test "normalizes only the first audio stream to PCM" do
    assert Assembler.normalize(@source, @wav, dependencies()) == {:ok, @wav}

    assert_received {:command, @executable, args, [stderr_to_stdout: true]}

    assert args ==
             ~w(-nostdin -n -hide_banner -loglevel error -protocol_whitelist file -i) ++
               [Path.absname(@source)] ++ ~w(-map 0:a:0) ++ @pcm ++ ["-f", "wav", @staged]

    assert_received {:publish, @staged, destination}
    assert destination == Path.absname(@wav)
    assert_received {:cleanup, @stage}
  end

  test "generates stereo silence with integer and fractional FFmpeg durations" do
    for {seconds, timestamp} <- [
          {2, "2000000us"},
          {1.001, "1001000us"},
          {0.0001, "100us"},
          {0.000023, "23us"}
        ] do
      assert Assembler.generate_silence(seconds, @wav, dependencies()) == {:ok, @wav}
      assert_received {:command, @executable, args, [stderr_to_stdout: true]}

      assert args ==
               ~w(-nostdin -n -hide_banner -loglevel error -f lavfi -i anullsrc=r=44100:cl=stereo -map 0:a:0 -t) ++
                 [timestamp] ++ @pcm ++ ["-f", "wav", @staged]
    end
  end

  test "concatenates the first audio streams in caller order, including repeated inputs" do
    paths = ["z.wav", "-a.wav", "z.wav"]
    [first, second, third] = Enum.map(paths, &Path.absname/1)

    assert Assembler.concatenate(paths, @mp3, dependencies()) == {:ok, @mp3}
    assert_received {:command, @executable, args, [stderr_to_stdout: true]}

    assert args ==
             ~w(-nostdin -n -hide_banner -loglevel error -protocol_whitelist file -i) ++
               [first] ++
               ~w(-protocol_whitelist file -i) ++
               [second] ++
               ~w(-protocol_whitelist file -i) ++
               [
                 third,
                 "-filter_complex",
                 "[0:a:0][1:a:0][2:a:0]concat=n=3:v=0:a=1[audio]",
                 "-map",
                 "[audio]"
               ] ++ ~w(-c:a libmp3lame -b:a 192k -f mp3) ++ [@staged]
  end

  test "concatenates a single input" do
    assert Assembler.concatenate([@source], @mp3, dependencies()) == {:ok, @mp3}
    assert_received {:command, @executable, args, _opts}
    assert "[0:a:0]concat=n=1:v=0:a=1[audio]" in args
  end

  test "uses the verified loudness targets and supports AIFF output" do
    output = "scratch/music.AIFF"
    assert Assembler.normalize_loudness(@source, output, dependencies()) == {:ok, output}
    assert_received {:command, @executable, args, [stderr_to_stdout: true]}

    assert args ==
             ~w(-nostdin -n -hide_banner -loglevel error -protocol_whitelist file -i) ++
               [Path.absname(@source)] ++
               ~w(-map 0:a:0 -af loudnorm=I=-18:TP=-1.5:LRA=11) ++
               @pcm ++ ["-f", "aiff", @staged]
  end

  test "rejects invalid or unrepresentable durations before I/O" do
    for duration <- [0, 0.0, -1, -0.5, nil, "1", 0.000022, 1.0e-7, 10 ** 30, 1.0e100] do
      assert Assembler.generate_silence(duration, @wav, no_io()) == {:error, :invalid_duration}
    end
  end

  test "rejects empty, non-list and improper concat inputs before I/O" do
    for paths <- [[], "one.wav", nil, %{}, ["one.wav" | :invalid]] do
      assert Assembler.concatenate(paths, @mp3, no_io()) == {:error, :invalid_input_paths}
    end
  end

  test "rejects malformed source paths before filesystem checks" do
    for path <- [nil, 1, ~c"track.wav", "", " \t", <<255>>, "bad\0.wav", "dir/"] do
      assert Assembler.normalize(path, @wav, no_io()) == {:error, :invalid_source_path}

      assert Assembler.normalize_loudness(path, @wav, no_io()) ==
               {:error, :invalid_source_path}

      assert Assembler.concatenate(["valid.wav", path], @mp3, no_io()) ==
               {:error, :invalid_source_path}
    end
  end

  test "rejects malformed outputs and unsupported muxers before staging or execution" do
    deps = %{no_io() | regular?: fn _ -> true end}

    for path <- [nil, ~c"output.wav", "", " \t", "bad\0.wav", <<255>>, "dir.wav/"] do
      assert Assembler.normalize(@source, path, deps) == {:error, :invalid_output_path}
      assert Assembler.normalize_loudness(@source, path, deps) == {:error, :invalid_output_path}
      assert Assembler.concatenate([@source], path, deps) == {:error, :invalid_output_path}
      assert Assembler.generate_silence(1, path, deps) == {:error, :invalid_output_path}
    end

    assert Assembler.generate_silence(1, "playlist.m3u8", deps) ==
             {:error, :unsupported_output_format}

    assert Assembler.concatenate([@source], @wav, deps) == {:error, :unsupported_output_format}
  end

  test "stops at a missing source and preserves the original concat error" do
    missing = Path.absname("missing.wav")

    deps = %{
      no_io()
      | regular?: fn
          ^missing -> false
          _ -> flunk("checked another source after a missing source")
        end
    }

    assert Assembler.normalize("missing.wav", @wav, deps) == {:error, :source_file_not_found}

    assert Assembler.normalize_loudness("missing.wav", @wav, deps) ==
             {:error, :source_file_not_found}

    assert Assembler.concatenate(["missing.wav", @source], @mp3, deps) ==
             {:error, :invalid_source_files}
  end

  test "rejects an absent output parent, existing entries and lstat errors before execution" do
    deps = %{no_io() | dir?: fn _ -> false end}
    assert Assembler.generate_silence(1, @wav, deps) == {:error, :output_directory_not_found}

    for type <- [:regular, :directory, :symlink, :other] do
      deps = %{no_io() | dir?: fn _ -> true end, lstat: fn _ -> {:ok, %File.Stat{type: type}} end}
      assert Assembler.generate_silence(1, @wav, deps) == {:error, :output_exists}
    end

    deps = %{no_io() | dir?: fn _ -> true end, lstat: fn _ -> {:error, :eacces} end}
    assert Assembler.generate_silence(1, @wav, deps) == {:error, {:output_path_error, :eacces}}
  end

  test "uses an explicitly configured executable instead of PATH" do
    configured = "/trusted/bin/ffmpeg"

    deps =
      Map.merge(dependencies(), %{
        ffmpeg_executable: configured,
        find_executable: fn ^configured -> configured end
      })

    assert Assembler.generate_silence(1, @wav, deps) == {:ok, @wav}
    assert_received {:command, ^configured, _, _}
  end

  test "rejects malformed executable configuration before resolution or staging" do
    deps = %{no_io() | dir?: fn _ -> true end, lstat: fn _ -> {:error, :enoent} end}

    for invalid <- [false, "", "relative/ffmpeg", "/bad\0path", <<255>>] do
      assert Assembler.generate_silence(1, @wav, Map.put(deps, :ffmpeg_executable, invalid)) ==
               {:error, :invalid_ffmpeg_configuration}
    end
  end

  @tag :tmp_dir
  test "rejects missing or non-executable configured files without falling back to PATH", %{
    tmp_dir: dir
  } do
    existing = Path.join(dir, "not-executable")
    File.write!(existing, "placeholder")
    File.chmod!(existing, 0o600)

    for path <- [existing, Path.join(dir, "missing")] do
      deps =
        Map.merge(no_io(), %{
          ffmpeg_executable: path,
          dir?: fn _ -> true end,
          lstat: fn _ -> {:error, :enoent} end,
          find_executable: fn ^path -> System.find_executable(path) end
        })

      assert Assembler.generate_silence(1, @wav, deps) == {:error, :invalid_ffmpeg_configuration}
    end
  end

  test "rejects invalid staging root configuration without invoking the staging adapter" do
    for invalid <- [false, "relative", "/bad\0path"] do
      deps =
        Map.merge(dependencies(), %{
          staging_root: invalid,
          create_stage: fn _ -> flunk("created a stage for invalid root") end
        })

      assert Assembler.generate_silence(1, @wav, deps) == {:error, :invalid_staging_root}
    end
  end

  test "missing FFmpeg prevents staging or execution" do
    deps = %{
      no_io()
      | dir?: fn _ -> true end,
        lstat: fn _ -> {:error, :enoent} end,
        find_executable: fn _ -> nil end
    }

    assert Assembler.generate_silence(1, @wav, deps) == {:error, :executable_not_found}
  end

  test "returns command failures and cleans the stage without publishing" do
    for {runner, error} <- [
          {fn _, _, _ -> {"invalid input", 23} end, {23, "invalid input"}},
          {fn _, _, _ -> :erlang.error(:enoent) end, {:command_start_failed, :enoent}}
        ] do
      deps = %{
        dependencies()
        | run_command: runner,
          publish: fn _, _ -> flunk("published after failed FFmpeg execution") end
      }

      assert Assembler.generate_silence(1, @wav, deps) == {:error, error}
      assert_received {:cleanup, @stage}
    end
  end

  test "returns staging failures before invoking FFmpeg" do
    deps = %{
      dependencies()
      | create_stage: fn _ -> {:error, :eacces} end,
        run_command: fn _, _, _ -> flunk("ran FFmpeg after staging failed") end
    }

    assert Assembler.generate_silence(1, @wav, deps) == {:error, {:output_setup_failed, :eacces}}
    refute_received {:cleanup, _}
  end

  test "returns publication failures and cleans the stage" do
    for {reason, error} <- [
          {:eexist, :output_exists},
          {:enotsup, {:output_publish_failed, :enotsup}}
        ] do
      deps = %{dependencies() | publish: fn _, _ -> {:error, reason} end}

      assert Assembler.generate_silence(1, @wav, deps) == {:error, error}
      assert_received {:cleanup, @stage}
    end
  end

  @tag :tmp_dir
  test "real filesystem preserves a late destination and removes failed stages", %{tmp_dir: dir} do
    destination = Path.join(dir, "lesson.wav")

    deps = %{
      staging_root: dir,
      find_executable: fn "ffmpeg" -> @executable end,
      run_command: fn _, args, _ ->
        File.write!(List.last(args), "staged")
        File.write!(destination, "other writer")
        {"", 0}
      end
    }

    assert Assembler.generate_silence(1, destination, deps) == {:error, :output_exists}
    assert File.read!(destination) == "other writer"
    assert File.ls!(dir) == ["lesson.wav"]

    failed_output = Path.join(dir, "failed.wav")

    deps = %{
      deps
      | run_command: fn _, args, _ ->
          File.write!(List.last(args), "partial")
          {"encode failed", 1}
        end
    }

    assert Assembler.generate_silence(1, failed_output, deps) == {:error, {1, "encode failed"}}
    assert File.ls!(dir) == ["lesson.wav"]
  end

  @tag :tmp_dir
  test "publishes a completed stage and preserves a dangling symlink", %{tmp_dir: dir} do
    destination = Path.join(dir, "lesson.wav")
    link = Path.join(dir, "link.wav")
    absent = Path.join(dir, "absent.wav")
    File.ln_s!(absent, link)

    deps = %{
      staging_root: dir,
      find_executable: fn "ffmpeg" -> @executable end,
      run_command: fn _, args, _ ->
        File.write!(List.last(args), "complete")
        {"", 0}
      end
    }

    assert Assembler.generate_silence(1, destination, deps) == {:ok, destination}
    assert File.read!(destination) == "complete"

    no_run = %{deps | run_command: fn _, _, _ -> flunk("ran FFmpeg for a dangling symlink") end}
    assert Assembler.generate_silence(1, link, no_run) == {:error, :output_exists}
    assert File.read_link!(link) == absent
    assert Assembler.generate_silence(1, destination, no_run) == {:error, :output_exists}
    assert File.read!(destination) == "complete"
    assert Enum.sort(File.ls!(dir)) == ["lesson.wav", "link.wav"]
  end

  @tag :tmp_dir
  test "creates a private stage under the configured root and preserves unexpected files", %{
    tmp_dir: dir
  } do
    root = Path.join(dir, "staging space")
    output = Path.join(dir, "failed.wav")
    File.mkdir!(root)

    deps = %{
      staging_root: root,
      find_executable: fn "ffmpeg" -> @executable end,
      run_command: fn _, args, _ ->
        staged = List.last(args)
        stage = Path.dirname(staged)
        assert Path.dirname(stage) == root
        assert Bitwise.band(File.stat!(stage).mode, 0o777) == 0o700
        File.write!(staged, "partial audio")
        File.write!(Path.join(stage, "unexpected"), "keep")
        send(self(), {:stage, stage})
        {"encode failed", 1}
      end
    }

    log =
      capture_log(fn ->
        assert Assembler.generate_silence(1, output, deps) == {:error, {1, "encode failed"}}
      end)

    assert log =~ "staging cleanup failed"
    assert_received {:stage, stage}
    assert File.ls!(stage) == ["unexpected"]
    assert File.read!(Path.join(stage, "unexpected")) == "keep"
    refute File.exists?(output)
  end

  @tag :tmp_dir
  test "rejects a shared writable staging root without a sticky bit", %{tmp_dir: dir} do
    root = Path.join(dir, "shared")
    File.mkdir!(root)
    File.chmod!(root, 0o777)

    deps = %{
      staging_root: root,
      find_executable: fn "ffmpeg" -> @executable end,
      run_command: fn _, _, _ -> flunk("ran FFmpeg with an unsafe staging root") end
    }

    assert Assembler.generate_silence(1, Path.join(dir, "lesson.wav"), deps) ==
             {:error, {:output_setup_failed, :eacces}}

    assert File.ls!(root) == []
  end

  test "reports cleanup errors without masking a successful publication" do
    deps = %{dependencies() | cleanup: fn _ -> {:error, :eacces} end}

    assert capture_log(fn ->
             assert Assembler.generate_silence(1, @wav, deps) == {:ok, @wav}
           end) =~ "staging cleanup failed"

    assert_received {:publish, @staged, _}
  end

  defp dependencies do
    %{
      regular?: fn _ -> true end,
      dir?: fn _ -> true end,
      lstat: fn _ -> {:error, :enoent} end,
      find_executable: fn "ffmpeg" -> @executable end,
      run_command: fn executable, args, opts ->
        send(self(), {:command, executable, args, opts})
        {"", 0}
      end,
      create_stage: fn _ -> {:ok, @stage} end,
      publish: fn staged, destination ->
        send(self(), {:publish, staged, destination})
        :ok
      end,
      cleanup: fn stage ->
        send(self(), {:cleanup, stage})
        :ok
      end
    }
  end

  defp no_io do
    unexpected = fn value -> flunk("unexpected I/O for #{inspect(value)}") end

    %{
      regular?: unexpected,
      dir?: unexpected,
      lstat: unexpected,
      find_executable: unexpected,
      create_stage: unexpected,
      run_command: fn command, _, _ -> unexpected.(command) end,
      publish: fn _, destination -> unexpected.(destination) end,
      cleanup: unexpected
    }
  end
end
