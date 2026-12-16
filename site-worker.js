// Static files need no code, except for two things: http:// visitors go to https://, and the video answers byte
// ranges, which Cloudflare's static files don't and Safari won't play a video without.
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.protocol === "http:") { url.protocol = "https:"; return Response.redirect(url.href, 301); }
    const file = await env.ASSETS.fetch(new Request(url, { method: request.method, headers: { "If-None-Match": request.headers.get("If-None-Match") ?? "" } }));
    if (!url.pathname.endsWith(".mp4") || file.status !== 200) return file;
    const headers = new Headers(file.headers);
    headers.set("Accept-Ranges", "bytes");
    const range = /^bytes=(\d*)-(\d*)$/.exec(request.headers.get("Range") ?? "");
    if (!range || !(range[1] || range[2]) || request.method !== "GET") return new Response(file.body, { headers });
    const bytes = await file.arrayBuffer(), size = bytes.byteLength;
    const start = range[1] ? Number(range[1]) : Math.max(0, size - Number(range[2]));
    const end = range[1] && range[2] ? Math.min(Number(range[2]), size - 1) : size - 1;
    if (start >= size || start > end) return new Response(null, { status: 416, headers: { "Content-Range": `bytes */${size}` } });
    headers.set("Content-Range", `bytes ${start}-${end}/${size}`);
    headers.delete("Content-Length");
    return new Response(bytes.slice(start, end + 1), { status: 206, headers });
  },
};
