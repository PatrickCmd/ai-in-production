import html
import textwrap

from fastapi import FastAPI, Query
from fastapi.responses import HTMLResponse
from openai import (
    APIConnectionError,
    APIError,
    APITimeoutError,
    AuthenticationError,
    OpenAI,
    RateLimitError,
)

app = FastAPI()

DEFAULT_MODEL = "gpt-5.4-mini"

SYSTEM_PROMPT = textwrap.dedent(
    """
    You write polished welcome content for a website that has just gone live in production.
    Output rules:
    - Return ONLY valid HTML fragment (no markdown, no ``` fences), meant to sit inside <main>.
    - Use clear structure: a short intro, one or two <section> blocks with <h2>, <p>, and optionally a <ul> of reasons to return or explore.
    - Use <strong> and <em> sparingly. Include one inviting call-to-action (bookmark, check back for updates, or similar)—do not invent URLs unless the user supplied one.
    - Tone must stay professional, warm, and credible—never loud, spammy, or gimmicky.
    - Aim for roughly 120–220 words of reader-visible text.
    """
).strip()


def _error_page(title: str, detail: str, hint: str | None = None) -> str:
    hint_block = f"<p class='hint'>{html.escape(hint)}</p>" if hint else ""
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8"/>
  <meta name="viewport" content="width=device-width, initial-scale=1"/>
  <title>{html.escape(title)}</title>
  <style>
    body {{ font-family: system-ui, sans-serif; max-width: 40rem; margin: 3rem auto; padding: 0 1.25rem; color: #1a1a1a; }}
    h1 {{ font-size: 1.25rem; }}
    p {{ line-height: 1.5; color: #444; }}
    .hint {{ font-size: 0.9rem; color: #666; }}
  </style>
</head>
<body>
  <h1>{html.escape(title)}</h1>
  <p>{html.escape(detail)}</p>
  {hint_block}
</body>
</html>"""


def _wrap_content(inner_html: str) -> str:
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8"/>
  <meta name="viewport" content="width=device-width, initial-scale=1"/>
  <title>Welcome — we’re live</title>
  <style>
    :root {{
      color-scheme: light dark;
      --fg: #0f172a;
      --muted: #475569;
      --bg: #f8fafc;
      --card: #ffffff;
      --accent: #2563eb;
    }}
    @media (prefers-color-scheme: dark) {{
      :root {{
        --fg: #f1f5f9;
        --muted: #94a3b8;
        --bg: #0f172a;
        --card: #1e293b;
        --accent: #60a5fa;
      }}
    }}
    body {{
      font-family: ui-sans-serif, system-ui, sans-serif;
      margin: 0;
      min-height: 100vh;
      background: var(--bg);
      color: var(--fg);
      line-height: 1.6;
    }}
    main {{
      max-width: 42rem;
      margin: 0 auto;
      padding: 2.5rem 1.25rem 3rem;
    }}
    main header h1 {{
      font-size: clamp(1.5rem, 4vw, 2rem);
      font-weight: 700;
      letter-spacing: -0.02em;
      margin: 0 0 0.5rem;
    }}
    main header p.lead {{
      margin: 0 0 1.75rem;
      color: var(--muted);
      font-size: 1.05rem;
    }}
    main section {{
      background: var(--card);
      border-radius: 12px;
      padding: 1.25rem 1.35rem;
      margin-bottom: 1rem;
      box-shadow: 0 1px 2px rgba(15, 23, 42, 0.06);
    }}
    main h2 {{
      font-size: 1.1rem;
      margin: 0 0 0.5rem;
    }}
    main p {{ margin: 0 0 0.75rem; }}
    main p:last-child {{ margin-bottom: 0; }}
    main ul {{ margin: 0.25rem 0 0; padding-left: 1.25rem; }}
    main li {{ margin: 0.35rem 0; }}
    main a {{ color: var(--accent); }}
    footer {{
      max-width: 42rem;
      margin: 0 auto;
      padding: 0 1.25rem 2rem;
      font-size: 0.85rem;
      color: var(--muted);
    }}
  </style>
</head>
<body>
  <main>
    {inner_html}
  </main>
  <footer>Generated for visitors — thanks for stopping by.</footer>
</body>
</html>"""


@app.get("/", response_class=HTMLResponse)
def instant(
    model: str = Query(
        default=DEFAULT_MODEL,
        description="OpenAI chat model id (e.g. gpt-5.4-mini, gpt-5-nano).",
        max_length=64,
    ),
    tone: str = Query(
        default="warm and professional",
        description="Voice for the copy (e.g. formal, friendly, concise).",
        max_length=120,
    ),
    audience: str = Query(
        default="first-time visitors discovering the site",
        description="Who the page should speak to.",
        max_length=200,
    ),
    brand: str | None = Query(
        default=None,
        description="Organization or product name to mention when appropriate.",
        max_length=120,
    ),
    focus: str | None = Query(
        default=None,
        description="Optional theme: e.g. product launch, community, documentation hub.",
        max_length=200,
    ),
    cta: str | None = Query(
        default=None,
        description="Optional call-to-action line the model should work in naturally.",
        max_length=200,
    ),
    url: str | None = Query(
        default=None,
        description="Optional real URL the model may link to (use https://…).",
        max_length=500,
    ),
):
    brand_q = html.escape(brand.strip(), quote=True) if brand and brand.strip() else None
    focus_q = html.escape(focus.strip(), quote=True) if focus and focus.strip() else None
    cta_q = html.escape(cta.strip(), quote=True) if cta and cta.strip() else None
    url_q = html.escape(url.strip(), quote=True) if url and url.strip() else None

    user_lines = [
        f"Tone: {html.escape(tone.strip(), quote=True)}",
        f"Audience: {html.escape(audience.strip(), quote=True)}",
        "Context: The site is live in production for the first time; welcome people and give them reasons to come back.",
    ]
    if brand_q:
        user_lines.append(f"Brand or site name to reflect: {brand_q}")
    if focus_q:
        user_lines.append(f"Emphasis / focus: {focus_q}")
    if cta_q:
        user_lines.append(f"Include this CTA idea (rewrite smoothly if needed): {cta_q}")
    if url_q:
        user_lines.append(
            f"If you add a link, use this href exactly once where it fits: {url_q}"
        )

    user_message = "\n".join(user_lines)
    messages = [
        {"role": "system", "content": SYSTEM_PROMPT},
        {"role": "user", "content": user_message},
    ]

    client = OpenAI()
    try:
        response = client.chat.completions.create(model=model, messages=messages)
    except RateLimitError as e:
        return HTMLResponse(
            _error_page(
                "Service busy",
                "The AI service is rate-limited right now. Please try again in a moment.",
                str(e) if str(e) else None,
            ),
            status_code=429,
        )
    except AuthenticationError as e:
        return HTMLResponse(
            _error_page(
                "Configuration error",
                "OpenAI authentication failed. Check OPENAI_API_KEY for this deployment.",
                str(e) if str(e) else None,
            ),
            status_code=502,
        )
    except (APIConnectionError, APITimeoutError) as e:
        return HTMLResponse(
            _error_page(
                "Connection problem",
                "Could not reach OpenAI in time. Check your network and try again.",
                str(e) if str(e) else None,
            ),
            status_code=503,
        )
    except APIError as e:
        code = getattr(e, "status_code", None)
        detail = str(e) if str(e) else "The model request was rejected."
        if code == 429:
            http_status = 429
        elif code in (401, 403):
            http_status = 502
        elif code is not None and code >= 500:
            http_status = 502
        else:
            http_status = 502
        return HTMLResponse(
            _error_page("AI request failed", detail, f"HTTP {code}" if code else None),
            status_code=http_status,
        )

    reply = response.choices[0].message.content
    if not reply:
        return HTMLResponse(
            _error_page(
                "Empty response",
                "The model returned no content. Try a different model or prompt parameters.",
            ),
            status_code=502,
        )

    inner = reply.strip()
    return HTMLResponse(_wrap_content(inner))
