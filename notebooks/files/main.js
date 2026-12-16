export async function init(ctx, { ops: initial, people }) {
  const mentions = people.length > 0;
  const cdn = "https://cdn.jsdelivr.net/npm";
  ctx.root.textContent = "Loading Quill…";
  try {
    await Promise.all([
      ctx.importCSS(`${cdn}/quill@2.0.3/dist/quill.snow.css`),
      ctx.importJS(`${cdn}/quill@2.0.3/dist/quill.js`)
    ]);
    if (mentions) {
      // The browser bundle registers its module and blot on window.Quill.
      await Promise.all([
        ctx.importCSS(`${cdn}/quill-mention@6.1.1/dist/quill.mention.css`),
        ctx.importJS(`${cdn}/quill-mention@6.1.1/dist/quill.mention.js`)
      ]);
    }
  } catch (error) {
    ctx.root.textContent = "Could not load the editor. Check access to cdn.jsdelivr.net and rerun the cell.";
    throw error;
  }
  ctx.root.innerHTML = `
    <style>
      .demo { color: #163438; font: 15px/1.5 system-ui; }
      .demo header, .demo label { display: flex; align-items: center; gap: .6rem; flex-wrap: wrap; }
      .demo header { justify-content: space-between; padding: 12px; background: #e7f4ef; border-radius: 8px; }
      .demo select, .demo header button { padding: .3rem .6rem; font: inherit; color: inherit; border: 1px solid #9dbbb5; border-radius: 4px; background: white; cursor: pointer; }
      .demo input { accent-color: #1b8271; }
      .panes { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 16px; }
      @media (max-width: 620px) { .panes { grid-template-columns: 1fr; } }
      .panes section { min-width: 0; }
      .demo h3 { margin: 14px 0 6px; font-size: 13px; letter-spacing: .06em; text-transform: uppercase; }
      .demo .ql-editor { min-height: 165px; font-size: 16px; }
      .demo .ql-container { height: auto; }
      .demo .ql-mention-list-container { max-width: 100%; }
      .result { min-height: 190px; padding: 8px 18px; border-left: 3px solid #1b8271; background: #f5faf8; overflow: auto; overflow-wrap: anywhere; }
      .result mark { background: #ffe580; }
      .source { margin: 0; padding: 14px; font: 13px/1.6 monospace; color: #d3f7e8; background: #143036;
                border-radius: 6px; max-height: 250px; white-space: pre-wrap; overflow-wrap: anywhere; overflow: auto; }
    </style>
    <div class="demo">
      <header>
        ${mentions ? "<strong>Type @ to add crew</strong>" :
          `<label>Example <select class="example"><option>Invitation</option><option>Packing list</option><option>Code</option></select></label>`}
        <label><input type="checkbox" ${mentions ? "checked" : ""}> ${mentions ? "Render mentions" : "Highlight bold"}</label>
        <button type="button">Reset example</button>
      </header>
      <div class="panes">
        <section><h3>Quill editor</h3><div class="editor"></div></section>
        <section><h3>Elixir preview</h3><div class="result"></div></section>
        <section><h3>Delta JSON</h3><pre class="source delta"></pre></section>
        <section><h3>HTML source</h3><pre class="source html"></pre></section>
      </div>
    </div>`;
  const find = (selector) => ctx.root.querySelector(selector);
  const examples = [
    initial,
    ["Breakfast", "Coffee", "Bread", "Water"].flatMap((insert, index) => [
      { insert }, { insert: "\n", attributes: { list: "bullet", indent: index === 1 || index === 2 ? 1 : 0 } }
    ]),
    [{ insert: "if tide < 2 do\n  :wait\nend\n", attributes: { "code-block": "elixir" } }]
  ];
  const modules = {
    toolbar: [
      [{ header: [1, 2, false] }], ["bold", "italic", "code-block"],
      [{ list: "ordered" }, { list: "bullet" }, { indent: "-1" }, { indent: "+1" }], ["clean"]
    ]
  };
  if (mentions) {
    modules.mention = {
      mentionDenotationChars: ["@"],
      source(term, show) {
        const query = term.toLowerCase();
        show(people.filter(({ value }) => value.toLowerCase().includes(query)), term);
      }
    };
  }
  const quill = new window.Quill(find(".editor"), { theme: "snow", modules });
  quill.root.setAttribute("aria-label", "Quill editor");
  const custom = find("header input");
  const render = () => {
    const json = JSON.stringify(quill.getContents(), null, 2);
    find(".delta").textContent = json;
    // Livebook uses postMessage, which cannot clone quill-mention's DOMStringMap.
    ctx.pushEvent("render", { ops: JSON.parse(json).ops, custom: custom.checked });
  };
  ctx.handleEvent("html", (html) => {
    find(".result").innerHTML = html;
    find(".html").textContent = html;
  });
  const picker = find(".example");
  const reset = () => {
    quill.setContents(examples[picker?.selectedIndex ?? 0], "silent");
    quill.history.clear();
    render();
  };
  if (picker) picker.onchange = reset;
  find("header button").onclick = reset;
  custom.onchange = render;
  quill.on("text-change", render);
  reset();
}
