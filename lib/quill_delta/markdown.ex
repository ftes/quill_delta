defmodule QuillDelta.Markdown do
  @moduledoc false

  alias QuillDelta.Formats
  alias QuillDelta.URLPolicy

  @markers %{"bullet" => "- ", "ordered" => "1. ", "checked" => "- [x] ", "unchecked" => "- [ ] "}

  def line(tokens, attrs, urls) do
    case Formats.block(attrs) do
      {:code, language} -> code_line(tokens, language)
      block -> rich_line(block, inlines(tokens, urls))
    end
  end

  defp code_line(tokens, lang) do
    # A language on a multiline insert can be repeated across many blocks.
    info = if byte_size(lang) <= 64 and lang != "plain" and lang =~ ~r/\A[\w.+#-]+\z/, do: lang, else: ""
    {{:code, info}, Enum.map_join(tokens, &elem(&1, 0))}
  end

  defp rich_line(block, body) do
    body = String.replace(body, ~r/\A {0,3}(?:\K[-+#=>]|\d{1,9}\K[.)])/, &("\\" <> &1))

    case block do
      {:header, level} -> {:paragraph, String.duplicate("#", level) <> " " <> body}
      :blockquote -> {:quote, "> " <> body}
      {:list, kind, depth} -> {:list, depth, @markers[kind] <> body}
      :paragraph -> {:paragraph, body}
    end
  end

  # A literal ! immediately before a link would turn it into an image.
  defp inlines(tokens, urls) do
    tokens
    |> Enum.chunk_by(fn {_, attrs} -> attrs["code"] == true end)
    |> Enum.flat_map(&merge_code/1)
    |> Enum.reverse()
    |> Enum.reduce([], fn token, rest ->
      part = inline(token, urls)

      case rest do
        ["[" <> _ | _] -> [String.replace_suffix(part, "!", "\\!") | rest]
        _ -> [part | rest]
      end
    end)
    |> IO.iodata_to_binary()
  end

  # Adjacent closing and opening backticks would become a single delimiter.
  # Keep only formatting that applies to the whole code span.
  defp merge_code([{_, %{"code" => true} = first}, _ | _] = run) do
    attrs =
      first
      |> Map.take(~w(code bold italic strike link))
      |> Map.filter(fn {key, value} -> Enum.all?(run, fn {_, attrs} -> attrs[key] == value end) end)

    [{Enum.map_join(run, &elem(&1, 0)), attrs}]
  end

  defp merge_code(run), do: run

  def render(lines) do
    lines
    |> Enum.chunk_by(&elem(&1, 0))
    |> Enum.map_join("\n\n", &group/1)
  end

  # Count actual ancestors: a skipped indent must not start a Markdown code block.
  defp group([{:list, _, _} | _] = lines) do
    {items, _} =
      Enum.map_reduce(lines, [], fn {:list, depth, body}, stack ->
        parents = Enum.drop_while(stack, &(&1 >= depth))
        {String.duplicate("   ", length(parents)) <> body, [depth | parents]}
      end)

    Enum.join(items, "\n")
  end

  defp group([{{:code, info}, _} | _] = lines) do
    body = Enum.map_join(lines, "\n", &elem(&1, 1))
    fence = ticks(body, 3)
    fence <> info <> "\n" <> body <> "\n" <> fence
  end

  defp group([{kind, _} | _] = lines) do
    separator = if kind == :paragraph, do: "\n\n", else: "\n"
    Enum.map_join(lines, separator, &elem(&1, 1))
  end

  defp inline({text, attrs}, urls) do
    content = if attrs["code"] == true, do: code(text), else: escape(text)
    label = content |> wrap(attrs["bold"], "**") |> wrap(attrs["italic"], "*") |> wrap(attrs["strike"], "~~")

    if URLPolicy.allowed?(attrs["link"], :link, urls) do
      url = String.replace(attrs["link"], ~r/[()&\\]/, &("\\" <> &1))
      "[" <> label <> "](" <> url <> ")"
    else
      label
    end
  end

  defp escape(text), do: String.replace(text, ~r/[\\`*_\[\]~<&|]/, &("\\" <> &1))

  defp wrap(text, true, marker) do
    case String.trim(text) do
      "" -> text
      inner -> String.replace(text, inner, marker <> inner <> marker, global: false)
    end
  end

  defp wrap(text, _, _), do: text

  defp code(text) do
    fence = ticks(text, 1)
    pad = if String.starts_with?(text, ["`", " "]) or String.ends_with?(text, ["`", " "]), do: " ", else: ""
    fence <> pad <> text <> pad <> fence
  end

  defp ticks(text, minimum) do
    size = Enum.reduce(Regex.scan(~r/`+/, text), minimum, fn [run], n -> max(n, byte_size(run) + 1) end)
    String.duplicate("`", size)
  end
end
