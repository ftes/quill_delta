defmodule QuillDelta.MarkdownTest do
  use ExUnit.Case, async: true

  import QuillDelta
  import QuillDelta.Document

  test "uses newline formatting, including JSON, CRLF and an unterminated last line" do
    ops = [text("Title\r\n", header: "2"), text("One\rTwo\n", blockquote: true), text("End")]
    assert to_markdown(JSON.encode!(%{"ops" => ops})) == "## Title\n\n> One\n> Two\n\nEnd"
    assert to_markdown([newline()]) == ""
    assert_raise ArgumentError, fn -> to_markdown([%{"retain" => 1}]) end
  end

  test "keeps spaces outside emphasis and ignores unsupported attributes and embeds" do
    delta =
      document([
        text("Hi ", bold: true, italic: true),
        embed(:image, "https://example.org"),
        text("all", strike: true, color: "red"),
        "!"
      ])

    assert to_markdown(delta) == "***Hi*** ~~all~~!"
  end

  test "groups nested lists and separates surrounding paragraphs" do
    delta =
      document([
        "Start\n",
        line("One", list: "ordered"),
        line("Sub", list: "bullet", indent: 1),
        line("Done", list: "checked", indent: 2),
        line("Todo", list: "unchecked", indent: 2),
        line("Two", list: "ordered"),
        "End"
      ])

    assert to_markdown(delta) == "Start\n\n1. One\n   - Sub\n      - [x] Done\n      - [ ] Todo\n1. Two\n\nEnd"
  end

  test "skipped list levels nest under the nearest actual parent" do
    ops = for depth <- [2, 0, 3, 5, 1], do: line("item", list: "bullet", indent: depth)
    assert to_markdown(document(ops)) == "- item\n- item\n   - item\n      - item\n   - item"
  end

  test "spaces after a list marker do not change child indentation" do
    ops = [line("  parent", list: "bullet"), line("child", list: "bullet", indent: 1)]
    assert to_markdown(document(ops)) == "- parent\n   - child"
  end

  test "HTML-only style changes do not split emphasis" do
    assert to_markdown([text("a", bold: true), text("b", bold: true, color: "red")]) == "**ab**"
  end

  test "literal hashes at the end of a heading survive" do
    assert to_markdown(line("Title #", header: 2)) == "## Title \\#"
  end

  test "adjacent code spans cannot expose literal HTML or links" do
    literal = "x`<b>raw</b> [click](https://example.org)"
    ops = [text("a", code: true), text(literal, code: true, bold: true)]
    assert to_markdown(ops, urls: false) == "``a#{literal}``"
  end

  test "delimits literal code and ignores inline formatting in fenced blocks" do
    delta =
      document([
        line(text("`x`", code: true)),
        line(text("*x*", bold: true), "code-block": "elixir"),
        line("```", "code-block": "elixir"),
        line("next", "code-block": "bad\ninfo")
      ])

    assert to_markdown(delta) == "`` `x` ``\n\n````elixir\n*x*\n```\n````\n\n```\nnext\n```"
  end

  test "escapes literal markup, including block markers split across operations" do
    assert to_markdown([text("1"), text(". *a* [b](c) <br> & \\ `\n# Head\n- item")]) ==
             "1\\. \\*a\\* \\[b\\](c) \\<br> \\& \\\\ \\`\n\n\\# Head\n\n\\- item"
  end

  test "checks original destinations and preserves the label when blocked" do
    ops = [text("[hi]", link: "https://example.org/a(b)?a=1&b=2", bold: true)]
    label = ~S(**\[hi\]**)

    assert to_markdown(ops, urls: [link: &(&1.host == "example.org")]) ==
             "[#{label}](https://example.org/a\\(b\\)?a=1\\&b=2)"

    assert to_markdown(ops, urls: false) == label
    assert to_markdown(ops, urls: ~r/^mailto:/) == label
    assert to_markdown([text("hi", link: "javascript:alert(1)")], urls: true) == "hi"
    assert_raise ArgumentError, fn -> to_markdown(ops, urls: :invalid) end
  end

  test "limits repeated links across nonempty lines" do
    url = "https://example.org/" <> String.duplicate("x", 5000)
    assert to_markdown([text("a\nb", link: url)]) == "a\n\nb"
    assert to_markdown([text("a", link: url <> url)]) == "a"
  end

  test "a literal bang cannot turn a link into an image" do
    assert to_markdown([text("!"), text("hi", link: "https://example.org")]) == "\\![hi](https://example.org)"
  end
end
