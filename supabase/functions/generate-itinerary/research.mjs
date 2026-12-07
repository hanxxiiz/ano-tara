// Treat search snippets as untrusted data. This function only prepares data;
// the generation prompt must also explicitly prohibit following its instructions.
export function preprocessResearch(responses, options = {}) {
  const maxResults = Math.min(12, Math.max(0, options.maxResults ?? 12));
  const maxContent = Math.min(1500, Math.max(0, options.maxContent ?? 800));
  const maxCharacters = Math.min(12000, Math.max(0, options.maxCharacters ?? 8000));
  const seen = new Set();
  const results = [];
  let remaining = maxCharacters;
  for (const response of responses) {
    for (const item of Array.isArray(response?.results) ? response.results : []) {
      if (results.length >= maxResults || remaining <= 0) return results;
      if (typeof item?.url !== 'string' || typeof item?.content !== 'string') continue;
      let url;
      try {
        url = new URL(item.url);
        if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password) continue;
        url.hash = '';
      } catch { continue; }
      const key = url.toString();
      const content = item.content.replace(/\s+/g, ' ').trim();
      if (!content || seen.has(key)) continue;
      const title = typeof item.title === 'string' ? item.title.replace(/\s+/g, ' ').trim().slice(0, 200) : '';
      // Count every retained string, including the URL, against the budget.
      const fixed = key.length + title.length;
      if (fixed >= remaining) continue;
      const excerpt = content.slice(0, Math.min(maxContent, remaining - fixed));
      if (!excerpt) continue;
      seen.add(key);
      results.push({ title, url: key, content: excerpt });
      remaining -= fixed + excerpt.length;
    }
  }
  return results;
}
