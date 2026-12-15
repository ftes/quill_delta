defmodule QuillDelta do
  @moduledoc """
  Renders Quill [Delta](https://quilljs.com/docs/delta) documents as HTML or Markdown.

  Pass the full document from `quill.getContents()` to `to_html/2` or `to_markdown/2`.
  See [Formats and embeds](formats.html) for built-ins and
  [Customize the HTML](rendering-options.html) for plugins.

  Use `QuillDelta.Document` to build or validate a document in Elixir.
  """

  alias QuillDelta.Formats
  alias QuillDelta.HTML
  alias QuillDelta.Markdown
  alias QuillDelta.Plugins
  alias QuillDelta.Registry
  alias QuillDelta.URLPolicy

  @type url_rule :: boolean() | Regex.t() | (URI.t() -> boolean())
  @type url_policy :: url_rule() | [image: url_rule(), video: url_rule(), link: url_rule()]

  @type option ::
          {:preserve_whitespace, boolean()}
          | {:quill_css, boolean()}
          | {:urls, url_policy()}
          | {:registry, Registry.t()}
          | {:plugins, [Plugins.registration()]}

  @doc """
  Returns an HTML fragment as a string.

  Accepts a string-keyed `%{"ops" => [...]}` map, its list of insert operations,
  or either encoded as JSON. Pass the whole document, including unchanged text.

  Each newline supplies the block formatting for the line it ends.
  Rendering tolerates a missing final newline and wraps trailing text in a
  paragraph. Unknown formats leave the content intact; unknown embeds are skipped.

  Raises `ArgumentError` for `retain`, `delete`, missing inserts or an invalid
  document shape. Invalid JSON raises `JSON.DecodeError`. To check the structure
  before rendering, pass decoded input to `QuillDelta.Document.validate/1`.

  ## Options

    * `:preserve_whitespace` - Wrap the output in a div with `white-space: pre-wrap`.
      Defaults to `false`.
    * `:quill_css` - Use Quill classes for alignment, direction and indentation.
      Supply the stylesheet and `.ql-editor` wrapper. Defaults to `false`.
    * `:registry` - A reusable `QuillDelta.Registry`. Defaults to the built-in renderers.
    * `:plugins` - Per-call registrations applied on top of the registry. See `QuillDelta.Plugins`.
    * `:urls` - Controls built-in links and media. Defaults to
      `[image: false, video: true, link: true]`. Set a boolean, a predicate on
      `URI` structs or a regex on the original URL globally or per type.
      A global rule replaces all three defaults, including the image rule.
      See [Render untrusted content](security-policy.html).

  ## Examples

      iex> QuillDelta.to_html(%{"ops" => [%{"insert" => "Tea & coffee\\n"}]})
      "<p>Tea &amp; coffee</p>"

      iex> QuillDelta.to_html([%{"insert" => "a   b\\n"}], preserve_whitespace: true)
      "<div style=\\"white-space: pre-wrap;\\"><p>a   b</p></div>"
  """
  @spec to_html(String.t() | map() | [map()], [option()]) :: String.t()
  def to_html(delta, opts \\ []) do
    URLPolicy.validate!(opts)
    registry = Keyword.get_lazy(opts, :registry, &Registry.new/0)
    registry = Registry.register(registry, Keyword.get(opts, :plugins, []))
    registry = Formats.configure_media(registry, Keyword.get(opts, :urls, []))
    opts = Keyword.put(opts, :registry, registry)

    delta
    |> lines(registry, &HTML.line(&1, &2, opts))
    |> HTML.render(opts)
  end

  @doc """
  Exports a document as Markdown. Accepts the same input as `to_html/2`.

  Supports paragraphs, headings, quotes, nested bullet and ordered lists,
  task lists, fenced code blocks, inline code, bold, italic, strike and links.
  Task lists and strike require a compatible Markdown reader. Other formats
  are ignored and embeds are skipped. Whitespace and adjacent formatting
  runs may render differently from Quill. Inline code containing 80 or more
  consecutive backticks falls back to escaped text for reader compatibility.

  The only option is `:urls`, with the same link rules and limits as `to_html/2`.
  Set `urls: false` to keep link labels without destinations. Markdown readers
  may still auto-link plain text. Sanitize any HTML generated downstream.

      iex> QuillDelta.to_markdown([%{"insert" => "Hello\\n", "attributes" => %{"header" => 2}}])
      "## Hello"
  """
  @spec to_markdown(String.t() | map() | [map()], urls: url_policy()) :: String.t()
  def to_markdown(delta, opts \\ []) do
    URLPolicy.validate!(opts)
    urls = Keyword.get(opts, :urls, [])

    delta
    |> lines(nil, &Markdown.line(&1, &2, urls))
    |> Markdown.render()
  end

  defp lines(delta, registry, render_line) do
    delta
    |> ops()
    |> Enum.flat_map(&normalize(&1, registry))
    |> build_lines(render_line)
  end

  defp ops(json) when is_binary(json), do: document_ops(JSON.decode!(json))
  defp ops(document), do: document_ops(document)

  defp document_ops(%{"ops" => ops}) when is_list(ops), do: ops
  defp document_ops(ops) when is_list(ops), do: ops
  defp document_ops(_), do: raise(ArgumentError, "expected a list of operations or a Delta document")

  # Only newlines carry block formatting, even when they share an op with text.
  defp normalize(%{"insert" => insert} = op, registry)
       when not is_map_key(op, "retain") and not is_map_key(op, "delete") do
    attrs = if is_map(op["attributes"]), do: op["attributes"], else: %{}
    normalize(insert, attrs, registry)
  end

  defp normalize(_, _), do: raise(ArgumentError, "expected a document Delta with insert operations")

  defp normalize(text, attrs, registry) when is_binary(text) do
    parts = String.split(text, ["\r\n", "\r", "\n"])
    attrs = Formats.limit_link(attrs, parts, byte_size(text), registry)

    parts
    |> Enum.intersperse(:newline)
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(&{&1, attrs})
  end

  defp normalize(embed, attrs, %Registry{} = registry) when is_map(embed) and map_size(embed) == 1 do
    [{name, value}] = Map.to_list(embed)

    with {scope, fun} <- Map.get(registry.embeds, name),
         node when node not in [nil, ""] <- fun.(value, attrs) do
      case scope do
        :embed -> [{:embed, node, attrs}]
        :block_embed -> [{:block, node}]
      end
    else
      _ -> []
    end
  end

  defp normalize(%{}, _, _), do: []
  defp normalize(_, _, _), do: raise(ArgumentError, "expected an insert string or embed")

  defp build_lines(tokens, render_line) do
    {blocks, pending} =
      Enum.reduce(tokens, {[], []}, fn
        {:newline, attrs}, {blocks, line} ->
          {[render_line.(Enum.reverse(line), attrs) | blocks], []}

        {:block, node}, {blocks, line} ->
          {[node | flush_line(blocks, line, render_line)], []}

        token, {blocks, line} ->
          {blocks, [token | line]}
      end)

    blocks |> flush_line(pending, render_line) |> Enum.reverse()
  end

  defp flush_line(blocks, [], _), do: blocks
  defp flush_line(blocks, line, render_line), do: [render_line.(Enum.reverse(line), %{}) | blocks]
end
