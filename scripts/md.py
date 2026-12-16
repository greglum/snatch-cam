"""The Markdown the website uses, turned into HTML: the changelog and the docs (docs/*.md).

Headings, paragraphs, lists (one level, numbered or not), > notes, ``` code blocks, | tables |, `code`, **bold**,
*italic* and [links](…). Inline <kbd> is kept as it is. Anything else is shown as text, not as HTML.
Headings get GitHub's ids, so a link to #a-heading works on GitHub and on the site alike.
Links are written so they also work on GitHub: to another page as page.md, to the rest of the site as
https://snatch.camera/…; on the site they become page.html and /….
"""
import html, re

SITE = "https://snatch.camera/"

def slug(text):
    """GitHub's heading id: lower case, punctuation dropped, spaces to hyphens."""
    return re.sub(r"[^\w\- ]", "", re.sub(r"<[^>]+>", "", text).lower()).replace(" ", "-")

def href(url):
    if url.startswith(SITE): return "/" + url[len(SITE):]
    if re.match(r"[a-z]+:", url): return url
    page, _, anchor = url.partition("#")
    if page.endswith(".md"): page = page[:-3] + ".html"
    if page == "index.html": page = "./"
    return page + ("#" + anchor if anchor else "")

def inline(s):
    keep = []   # code spans and <kbd>, kept away from the rest
    def hold(h): keep.append(h); return f"\0{len(keep) - 1}\0"
    s = re.sub(r"`([^`]+)`", lambda m: hold(f"<code>{html.escape(m[1], quote=False)}</code>"), s)
    s = re.sub(r"<kbd>([^<]+)</kbd>", lambda m: hold(f"<kbd>{html.escape(m[1], quote=False)}</kbd>"), s)
    s = html.escape(s, quote=False)
    s = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)
    s = re.sub(r"(?<![\w*])\*([^*\s][^*]*?)\*(?![\w*])", r"<i>\1</i>", s)
    s = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", lambda m: f'<a href="{html.escape(href(m[2]))}">{m[1]}</a>', s)
    return re.sub(r"\0(\d+)\0", lambda m: keep[int(m[1])], s)

def code(lines, lang):
    out = []
    for l in lines:
        l = html.escape(l, quote=False)
        # Comments in shell examples are dimmed: a # at the start, or after two spaces.
        if lang in ("sh", "shell"): l = re.sub(r"(^|  )(# .*)$", r'\1<span class="c">\2</span>', l)
        out.append(l)
    return f"<pre><code>{chr(10).join(out)}</code></pre>"

def table(lines):
    # A | inside a cell is written \| (as on GitHub).
    rows = [[inline(c.strip().replace("\\|", "|")) for c in re.split(r"(?<!\\)\|", l.strip().strip("|"))] for l in lines]
    head, body = rows[0], rows[2:]
    return ('<div class="scroll"><table><thead><tr>' + "".join(f"<th>{c}</th>" for c in head) + "</tr></thead><tbody>"
            + "".join("<tr>" + "".join(f"<td>{c}</td>" for c in r) + "</tr>" for r in body) + "</tbody></table></div>")

def listing(lines, ordered):
    items = []
    for l in lines:
        m = re.match(r"(?:[-*]|\d+\.) (.*)", l)
        if m: items.append(m[1])
        else: items[-1] += " " + l.strip()   # an item's next line
    tag = "ol" if ordered else "ul"
    return f"<{tag}>" + "".join(f"<li>{inline(i)}</li>" for i in items) + f"</{tag}>"

def to_html(text, lead=False):
    """lead: the first paragraph after the <h1> is the page's introduction (class="lead")."""
    out, lines, i = [], text.split("\n"), 0
    after_h1 = False
    while i < len(lines):
        line = lines[i]
        if not line.strip(): i += 1; continue
        if line.startswith("```"):
            j = i + 1
            while j < len(lines) and not lines[j].startswith("```"): j += 1
            out.append(code(lines[i + 1:j], line[3:].strip())); i = j + 1; continue
        # The rest are blocks that run until a blank line.
        if m := re.match(r"(#{1,3}) (.*)", line):   # a heading is one line
            level, title = len(m[1]), inline(m[2])
            out.append(f"<h1>{title}</h1>" if level == 1 else f'<h{level} id="{slug(m[2])}">{title}</h{level}>')
            after_h1 = level == 1
            i += 1; continue
        j = i
        while j < len(lines) and lines[j].strip() and not lines[j].startswith(("```", "#")): j += 1
        block, i = lines[i:j], j
        if all(l.startswith("|") for l in block): out.append(table(block))
        elif block[0].startswith("> "): out.append(f'<p class="note">{inline(" ".join(l[2:] for l in block))}</p>')
        elif re.match(r"[-*] ", block[0]): out.append(listing(block, False))
        elif re.match(r"\d+\. ", block[0]): out.append(listing(block, True))
        else: out.append(("<p class=\"lead\">" if lead and after_h1 else "<p>") + inline(" ".join(block)) + "</p>")
        after_h1 = False
    return "\n".join(out)

def title(text):
    """The text of the first # heading."""
    return re.search(r"^# (.*)$", text, re.M)[1]

def lead(text):
    """The first paragraph after the # heading, as plain text, for a page's description."""
    after = text[re.search(r"^# .*$", text, re.M).end():]
    para = next(b for b in after.strip().split("\n\n") if b.strip())
    return re.sub(r"[`*]|\[([^\]]+)\]\([^)]*\)", lambda m: m[1] or "", " ".join(para.split("\n")))
