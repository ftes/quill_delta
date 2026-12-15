import { Parser } from 'commonmark';

const parser = new Parser();

// Keep parsed node types and literal content, including unsanitized raw HTML.
export function parse(markdown) {
  const walker = parser.parse(markdown).walker();
  const nodes = [];
  let depth = 0;
  for (let event; (event = walker.next());) {
    const { node, entering } = event;
    if (node.type === 'list') depth += entering ? 1 : -1;
    if (!entering || node.type === 'document') continue;
    nodes.push([node.type, node.type === 'item' ? depth : node.literal ?? node.destination]);
  }
  return nodes;
}
