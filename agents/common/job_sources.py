"""Shared job fetchers: Built In (JSON-LD on listing pages) and LinkedIn (guest jobs HTML API)."""

from __future__ import annotations

import html as html_lib
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass

USER_AGENT = "Mozilla/5.0 (compatible; nanovm-job-agent/1.0)"


GONE_JOB_RE = re.compile(
    r"(no longer (available|accepting applications?|open)|"
    r"position (has been |is )?filled|"
    r"job (has been |is )?closed|"
    r"this (job|position|role) (is )?no longer|"
    r"listing (has )?expired|"
    r"job you(?:'re| are)? looking for (?:is )?no longer|"
    r"the job you requested was not found|"
    r"page (?:could not be found|not found)|"
    r"404[\s\-–—]*not found|"
    r"(?:position|job) (?:doesn't|does not) exist)",
    re.I,
)


def _read_response_snippet(resp: object, *, max_bytes: int) -> tuple[int, str]:
    status = int(getattr(resp, "status", 200))
    chunks: list[bytes] = []
    read = getattr(resp, "read", None)
    if not callable(read):
        return status, ""
    n = 0
    while n < max_bytes:
        block = read(min(8192, max_bytes - n))
        if not block:
            break
        chunks.append(block)
        n += len(block)
    return status, b"".join(chunks).decode("utf-8", errors="replace")


def _linkedin_job_live(url: str, *, timeout: float) -> bool:
    match = re.search(r"linkedin\.com/jobs/view/(?:[^/]+-)?(\d+)", url, re.I)
    if not match:
        return True
    job_id = match.group(1)
    api = f"https://www.linkedin.com/jobs-guest/jobs/api/jobPosting/{job_id}"
    req = urllib.request.Request(api, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            status, body = _read_response_snippet(resp, max_bytes=48_000)
            if status >= 400:
                return False
            if GONE_JOB_RE.search(body):
                return False
            return bool(body.strip())
    except urllib.error.HTTPError as exc:
        return exc.code not in (404, 410)
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        return False


def is_reachable_apply_url(
    url: str,
    *,
    timeout: float = 12.0,
    max_bytes: int = 96_000,
) -> bool:
    """
    True when the posting still looks live (HTTP ok + body not a closed/expired page).
    LinkedIn uses the guest jobPosting API; other sites use a short GET + phrase scan.
    """
    if not url.startswith(("http://", "https://")):
        return False
    host = urllib.parse.urlparse(url).netloc.lower()
    if host.endswith("linkedin.com"):
        return _linkedin_job_live(url, timeout=timeout)

    req = urllib.request.Request(
        url,
        headers={"User-Agent": USER_AGENT, "Accept": "text/html,application/xhtml+xml,*/*"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            status, body = _read_response_snippet(resp, max_bytes=max_bytes)
            if status >= 400:
                return False
            if GONE_JOB_RE.search(body):
                return False
            return True
    except urllib.error.HTTPError as exc:
        if exc.code in (404, 410):
            return False
        if exc.code in (401, 403, 429, 999):
            return False
        if 300 <= exc.code < 400:
            return True
        try:
            body = exc.read().decode("utf-8", errors="replace")[:max_bytes]
        except OSError:
            body = ""
        if GONE_JOB_RE.search(body):
            return False
        return False
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        return False


_APPLY_URL_IN_MRKDWN = re.compile(
    r"<(https?://[^|>]+)\|",
    re.I,
)
_APPLY_URL_PLAIN = re.compile(
    r"(?<![\w/])(https?://[^\s|<>\]\)]+)",
    re.I,
)


def primary_apply_url_in_block(block: str) -> str | None:
    for pattern in (_APPLY_URL_IN_MRKDWN, _APPLY_URL_PLAIN):
        m = pattern.search(block)
        if m:
            return m.group(1).rstrip(".,);")
    return None


def prune_dead_job_blocks_mrkdwn(mrkdwn: str) -> str:
    """Remove numbered items whose apply link fails is_reachable_apply_url."""
    if os.environ.get("NANOVM_SKIP_URL_CHECK", "").strip().lower() in ("1", "true", "yes"):
        return mrkdwn

    parts = re.split(r"(?m)(?=^\d+\.\s)", mrkdwn.strip())
    if len(parts) <= 1:
        return mrkdwn

    head = ""
    blocks = parts
    if parts[0] and not re.match(r"^\d+\.\s", parts[0]):
        head = parts[0].rstrip()
        blocks = parts[1:]

    kept: list[str] = []
    n = 0
    for block in blocks:
        if not block.strip():
            continue
        url = primary_apply_url_in_block(block)
        if url and not is_reachable_apply_url(url):
            print(f"skip dead composer link: {url}", file=sys.stderr)
            continue
        n += 1
        kept.append(re.sub(r"^\d+\.", f"{n}.", block, count=1))

    if not kept:
        return head
    body = "\n".join(kept).strip()
    return f"{head}\n{body}".strip() if head else body


@dataclass(frozen=True)
class ExternalJob:
    title: str
    apply_url: str
    source: str


def _http_get(url: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return resp.read().decode("utf-8", "replace")


def fetch_builtin_item_list(page_url: str) -> list[tuple[str, str, str]]:
    """Return (title, job_url, description_snippet) from Built In listing page schema.org JSON-LD."""
    raw = _http_get(page_url)
    for m in re.finditer(r'<script type="application/ld[^"]*">\s*', raw):
        start = m.end()
        end = raw.find("</script>", start)
        if end < 0:
            continue
        chunk = html_lib.unescape(raw[start:end])
        try:
            data = json.loads(chunk)
        except json.JSONDecodeError:
            continue
        graph = data.get("@graph") if isinstance(data, dict) else None
        if not isinstance(graph, list):
            continue
        out: list[tuple[str, str, str]] = []
        for node in graph:
            if not isinstance(node, dict) or node.get("@type") != "ItemList":
                continue
            for el in node.get("itemListElement", []):
                if not isinstance(el, dict):
                    continue
                item = el.get("item")
                if not isinstance(item, dict):
                    item = el
                name = (item.get("name") or "").strip()
                url = (item.get("url") or "").strip()
                desc = (item.get("description") or "").strip()
                if name and url.startswith("http"):
                    out.append((name, url, desc))
        return out
    return []


def linkedin_guest_search(
    *,
    keywords: str,
    location: str,
    remote: bool = False,
    count: int = 25,
    time_filter: str = "r604800",
) -> list[ExternalJob]:
    """
    Public LinkedIn jobs HTML API (no auth). Returns apply URLs to linkedin.com/jobs/view/...
    remote=True sets f_WT=2 (remote work filter).
    """
    params: dict[str, str] = {
        "keywords": keywords,
        "location": location,
        "start": "0",
        "count": str(count),
        "f_TPR": time_filter,
    }
    if remote:
        params["f_WT"] = "2"
    q = urllib.parse.urlencode(params)
    url = f"https://www.linkedin.com/jobs-guest/jobs/api/seeMoreJobPostings/search?{q}"
    try:
        raw = _http_get(url)
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        print(f"linkedin skip ({keywords} @ {location}): {exc}", file=sys.stderr)
        return []

    # Split on job cards; each card has one full-link and metadata.
    parts = re.split(r'data-entity-urn="urn:li:jobPosting:', raw)
    jobs: list[ExternalJob] = []
    for part in parts[1:]:
        href_m = re.search(
            r'href="(https://www\.linkedin\.com/jobs/view/[^"?]+)',
            part,
        )
        if not href_m:
            continue
        apply_url = href_m.group(1)
        title_m = re.search(r'base-search-card__title[^>]*>\s*([^<]+)', part)
        title = title_m.group(1).strip() if title_m else ""
        if not title:
            sr = re.search(r'<span class="sr-only">\s*([^<]+)', part)
            title = sr.group(1).strip() if sr else ""
        loc_m = re.search(r'job-search-card__location[^>]*>\s*([^<]+)', part)
        loc_line = loc_m.group(1).strip() if loc_m else ""
        blob = f"{title}\n{loc_line}"
        jobs.append(
            ExternalJob(
                title=blob.strip(),
                apply_url=apply_url,
                source=f"LinkedIn ({keywords} @ {location})",
            )
        )
    return jobs
