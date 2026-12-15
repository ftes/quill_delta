# QuillDelta

[![Hex.pm Version](https://img.shields.io/hexpm/v/quill_delta)](https://hex.pm/packages/quill_delta)
[![Hex Docs](https://img.shields.io/badge/hex-docs-lightgreen.svg)](https://hexdocs.pm/quill_delta/)
[![License](https://img.shields.io/hexpm/l/quill_delta.svg)](https://github.com/ftes/quill_delta/blob/main/LICENSE.md)
[![CI](https://img.shields.io/github/actions/workflow/status/ftes/quill_delta/ci.yml)](https://github.com/ftes/quill_delta/actions/workflows/ci.yml)

Render [Quill Delta](https://quilljs.com/docs/delta) documents as HTML or Markdown in Elixir,
or [build and validate them](docs/documents.md) on the server.
Store the Delta for editing and generate HTML for a web page, email or PDF
without running Quill on the server.

```elixir
delta = %{"ops" => [
  %{"insert" => "Hello "},
  %{"insert" => "world", "attributes" => %{"bold" => true}},
  %{"insert" => "!\n"}
]}

QuillDelta.to_html(delta)
# => "<p>Hello <strong>world</strong>!</p>"

QuillDelta.to_markdown(delta)
# => "Hello **world**!"
```

Pass the full document from `quill.getContents()` as JSON, a decoded map or
the list of inserts. QuillDelta doesn't apply edits (`retain` or `delete`).
Images are opt-in: see [URL policies](docs/security-policy.md#links) before enabling them.

Markdown export supports headings, quotes, nested lists, tasks, code, emphasis,
strikethrough and links. It skips embeds and ignores HTML plugins and styling.
Use `urls: false` to export link labels without destinations.

## Installation

Add QuillDelta to `deps` in `mix.exs` (Elixir 1.18 or later):

```elixir
{:quill_delta, "~> 0.9.0"}
```

Run `mix deps.get`, then try the example in `iex -S mix`. Or edit a document
in Quill and compare the Delta, HTML source and preview in the
[interactive notebook](https://github.com/ftes/quill_delta/blob/main/notebooks/demo.livemd).

[![Run in Livebook](https://livebook.dev/badge/v1/blue.svg)](https://livebook.dev/run?url=https%3A%2F%2Fgithub.com%2Fftes%2Fquill_delta%2Fblob%2Fmain%2Fnotebooks%2Fdemo.livemd)

## Migrating from delta_html

Replace the old dependency with `{:quill_delta, "~> 0.9.0"}` and run
`mix deps.get`. Change `DeltaHtml` to `QuillDelta` in module names.
Stored documents need no conversion.

Images are now opt-in. Use `urls: [image: true]` to enable them, or restrict
hosts with a URI predicate. Replace `link_sanitization: :strict` with
`urls: [link: &(&1.scheme in ~w(http https mailto))]`. See the
[URL policy](docs/security-policy.md#links) for the new defaults.

## Guides

- [Render a Quill document](docs/getting-started.md) from editor to Phoenix template.
- [Check supported formats and embeds](docs/formats.md) and [differences from Quill](docs/quill-parity.md).
- [Customize the HTML](docs/rendering-options.md) with Quill CSS, mentions or your own renderers.
- [Render untrusted content](docs/security-policy.md) with a policy for links and remote images.
- [Build and validate documents](docs/documents.md) in Elixir with `QuillDelta.Document`.

See [Contributing](https://github.com/ftes/quill_delta/blob/main/CONTRIBUTING.md) for development and testing.
