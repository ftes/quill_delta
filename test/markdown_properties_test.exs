defmodule QuillDelta.MarkdownPropertiesTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import QuillDelta.Document

  alias QuillDelta.Generators

  @moduletag :quill

  setup_all do
    path = Path.expand("../quill_harness", __DIR__)
    start_supervised!({NodeJS.Supervisor, name: __MODULE__, path: path, pool_size: 1})
    :ok
  end

  defp parse(ops, opts \\ []) do
    markdown = QuillDelta.to_markdown(ops, opts)
    NodeJS.call!({"commonmark.mjs", :parse}, [markdown], name: __MODULE__, binary: true)
  end

  defp literal do
    one_of([
      Generators.text(),
      string(~c" `*_<>[]!()~|\\#&-+.", min_length: 1, max_length: 40),
      member_of(["# title", "1. item", "---", "> quote", "<b>html</b>", "[x](https://example.org)", "```", " "])
    ])
  end

  property "literal text remains one plain paragraph across operation boundaries" do
    check all(
            parts <- list_of(literal(), min_length: 1, max_length: 6),
            raw = Enum.join(parts),
            value = String.trim(raw),
            value != ""
          ) do
      assert [["paragraph", _] | nodes] = parse(Enum.map(String.graphemes(raw), &text/1))
      assert Enum.all?(nodes, fn [type, _] -> type == "text" end)
      assert Enum.map_join(nodes, &List.last/1) == value
    end
  end

  test "an indented paragraph after a list cannot turn into a nested heading" do
    nodes = parse(document([line("a", list: "bullet"), line("    # title")]))
    assert for(["text", text] <- nodes, into: "", do: text) == "a# title"
    refute Enum.any?(nodes, fn [type, _] -> type in ~w(heading code_block) end)
  end

  test "code stays literal at the cmark-gfm delimiter limit" do
    for n <- [79, 80, 81] do
      value = String.duplicate("`", n) <> " <b>raw</b> [click](https://example.org)"
      assert [["paragraph", _] | nodes] = parse([text(value, code: true)], urls: false)
      expected = if n < 80, do: "code", else: "text"
      assert Enum.all?(nodes, fn [type, _] -> type == expected end)
      assert Enum.map_join(nodes, &List.last/1) == value
    end
  end

  test "adjacent code spans retain distinct allowed links" do
    urls = ["https://example.org/a", "https://example.org/b"]
    nodes = parse(Enum.map(urls, &text("code", code: true, link: &1)))
    assert for(["link", dest] <- nodes, do: dest) == urls
  end

  property "adjacent inline code preserves literal content and backticks" do
    check all(parts <- list_of(literal(), min_length: 1, max_length: 5)) do
      value = Enum.join(parts)
      assert [["paragraph", _], ["code", ^value]] = parse(Enum.map(parts, &text(&1, code: true)))
    end
  end

  property "a code fence contains every source line, including embedded fences" do
    check all(lines <- list_of(literal(), min_length: 1, max_length: 6)) do
      ops = Enum.flat_map(lines, &line(&1, "code-block": true))
      expected = Enum.join(lines, "\n") <> "\n"
      assert [["code_block", ^expected]] = parse(ops)
    end
  end

  property "disabling URLs cannot create links, images or raw HTML" do
    check all(parts <- list_of({literal(), Generators.inline()}, min_length: 1, max_length: 6)) do
      ops = for {s, attrs} <- parts, do: text(s, Map.put(attrs, "link", "https://example.org"))
      refute Enum.any?(parse(ops, urls: false), fn [type, _] -> type in ~w(link image html_inline html_block) end)
    end
  end

  property "an allowed link keeps its destination and cannot turn into an image" do
    check all(url <- Generators.url(), label <- literal()) do
      url = url <> "&q=(x)"
      nodes = parse([text("!"), text(label, link: url)])
      assert for([type, dest] <- nodes, type in ~w(link image), do: {type, dest}) == [{"link", url}]
    end
  end

  property "mixed lists keep item order and nest only under actual parents" do
    check all(items <- list_of({integer(0..8), member_of(~w(ordered bullet))}, min_length: 1, max_length: 20)) do
      ops = for {{depth, kind}, i} <- Enum.with_index(items), do: line("item#{i}", list: kind, indent: depth)
      nodes = parse(document(ops))
      assert for(["text", s] <- nodes, do: s) == Enum.map(0..(length(items) - 1), &"item#{&1}")
      assert for(["item", depth] <- nodes, do: depth) == depths(items)
    end
  end

  # The nearest preceding shallower item is the parent.
  defp depths(items) do
    for {item, i} <- Enum.with_index(items), do: depth(item, Enum.reverse(Enum.take(items, i)))
  end

  defp depth(_, []), do: 1
  defp depth({d, _}, [{p, _} = parent | rest]) when p < d, do: 1 + depth(parent, rest)
  defp depth(item, [_ | rest]), do: depth(item, rest)
end
