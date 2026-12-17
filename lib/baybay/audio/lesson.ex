defmodule Baybay.Audio.Lesson do
  @moduledoc """
  A curated excerpt (times in seconds) and its ordered bilingual script.
  Each entry's English text combines translation and context.
  """
  @enforce_keys [:source, :start, :duration, :entries, :translation]
  defstruct @enforce_keys ++ [pause_ms: 500]

  def script(%__MODULE__{entries: [_ | _] = entries, translation: translation}) do
    lines = Enum.flat_map(entries, &entry_lines/1) ++ [en: translation]

    if Enum.all?(lines, fn {_, text} -> is_binary(text) and String.trim(text) != "" end),
      do: {:ok, lines},
      else: {:error, :invalid_script}
  end

  def script(_), do: {:error, :invalid_script}

  defp entry_lines(%{spanish: spanish, english: english} = entry) do
    case Map.get(entry, :grammar) do
      nil -> [es: spanish, en: english]
      grammar -> [es: spanish, en: english, en: grammar]
    end
  end

  defp entry_lines(_), do: [es: nil]
end
