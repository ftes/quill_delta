defmodule QuillDelta.HTML do
  @moduledoc false

  alias QuillDelta.Formats
  alias QuillDelta.Registry

  # Delay inline rendering until we know whether the line is plain code.
  def line(tokens, attrs, opts) do
    case Formats.block(attrs) do
      {:code, language} -> code_line(tokens, language)
      block -> rich_line(block, Enum.map(tokens, &inline(&1, opts)), attrs, opts)
    end
  end

  def render(blocks, opts) do
    blocks
    |> render_blocks(opts[:registry], [])
    |> maybe_preserve_whitespace(opts[:preserve_whitespace])
    |> LazyHTML.Tree.to_html()
  end

  defp code_line(line, language) do
    text = for {text, _} <- line, do: text
    {:group, "code-block", language, {"p", [], text}}
  end

  defp rich_line({:header, _}, body, attrs, opts), do: render_line("header", attrs["header"], body, attrs, opts)
  defp rich_line(:blockquote, body, attrs, opts), do: render_line("blockquote", true, body, attrs, opts)

  defp rich_line({:list, kind, depth}, body, attrs, opts) do
    classes = if opts[:quill_css], do: line_attrs(attrs, opts, "indent"), else: []
    {:item, depth, kind, classes, body}
  end

  defp rich_line(:paragraph, body, attrs, opts) do
    case Enum.find(opts[:registry].group, fn {name, _} -> name not in ["list", "code-block"] and attrs[name] end) do
      {name, _} -> {:group, name, attrs[name], {"p", line_attrs(attrs, opts), body}}
      nil -> render_line("paragraph", true, body, attrs, opts)
    end
  end

  defp render_line(name, value, body, attrs, opts) do
    paragraph = {"p", line_attrs(attrs, opts), body}

    # Read only registered keys. Updating the shared map can rehash unknown keys on every line.
    Enum.reduce(opts[:registry].block, paragraph, fn
      {^name, render}, node -> render.(value, node) || node
      {key, _}, node when key in ~w(list paragraph header blockquote) -> node
      {key, render}, node when is_map_key(attrs, key) -> render.(attrs[key], node) || node
      _, node -> node
    end)
  end

  defp line_attrs(attrs, opts, except \\ nil) do
    mode = if opts[:quill_css], do: :class, else: :style

    parts =
      for {name, fun} <- opts[:registry].attribute,
          name != except,
          Map.has_key?(attrs, name),
          part = fun.(attrs[name], mode),
          do: part

    if parts == [], do: [], else: [{Atom.to_string(mode), Enum.join(parts, " ")}]
  end

  defp render_blocks([], _, html), do: Enum.reverse(html)

  defp render_blocks([{:item, _, _, _, _} | _] = blocks, registry, html) do
    {nodes, rest} = lists(blocks, 0, [], registry)
    render_blocks(rest, registry, Enum.reverse(nodes, html))
  end

  defp render_blocks([{:group, name, value, _} | _] = blocks, registry, html) do
    {lines, rest} = Enum.split_while(blocks, &match?({:group, ^name, _, _}, &1))
    render = Registry.fetch!(registry, :group, name)
    node = render.(value, Enum.map(lines, &elem(&1, 3)))
    render_blocks(rest, registry, [node | html])
  end

  defp render_blocks([node | rest], registry, html), do: render_blocks(rest, registry, [node | html])

  # Consume this level and its descendants. On a depth jump, synthesize
  # an empty parent of the incoming kind without consuming the actual item.
  defp lists([{:item, depth, kind, attrs, body} | tail] = blocks, level, acc, registry) when depth >= level do
    {attrs, body, rest} = if depth == level, do: {attrs, body, tail}, else: {[], [], blocks}
    {nested, rest} = lists(rest, level + 1, [], registry)
    node = {"li", attrs, body ++ nested}
    item = if depth == level, do: Registry.fetch!(registry, :block, "list").(kind, node) || node, else: node

    # Keep the kind until the level closes: three kinds render as ul.
    acc =
      case acc do
        [{^kind, items} | prev] -> [{kind, [item | items]} | prev]
        _ -> [{kind, [item]} | acc]
      end

    lists(rest, level, acc, registry)
  end

  defp lists(rest, _, acc, registry) do
    render = Registry.fetch!(registry, :group, "list")

    nodes =
      Enum.reduce(acc, [], fn {kind, items}, nodes ->
        [render.(kind, Enum.reverse(items)) | nodes]
      end)

    {nodes, rest}
  end

  defp inline({:embed, node, attrs}, opts), do: inline({node, attrs}, opts)
  defp inline({node, attrs}, _) when map_size(attrs) == 0, do: node

  defp inline({node, attrs}, opts) do
    for {name, fun} <- opts[:registry].inline, Map.has_key?(attrs, name), reduce: node do
      current ->
        result = if is_function(fun, 3), do: fun.(attrs[name], current, opts), else: fun.(attrs[name], current)
        result || current
    end
  end

  defp maybe_preserve_whitespace(html, true), do: [{"div", [{"style", "white-space: pre-wrap;"}], html}]
  defp maybe_preserve_whitespace(html, _), do: html
end
