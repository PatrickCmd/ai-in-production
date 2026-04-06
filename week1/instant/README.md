# Instant

A tiny **FastAPI** app that serves a single HTML page. Each visit calls the **OpenAI Chat Completions** API to generate a professional welcome message (structured HTML) for first-time visitors.

## Prerequisites

- Python 3.10+ (uses `str | None` typing)
- An [OpenAI API key](https://platform.openai.com/api-keys)

## Setup (local)

```bash
cd week1/instant
python -m venv .venv
source .venv/bin/activate   # Windows: .venv\Scripts\activate
pip install -r requirements.txt
export OPENAI_API_KEY="sk-..."   # or set it in your shell profile / IDE
```

Run the app:

```bash
uvicorn instant:app --reload --host 0.0.0.0 --port 8000
```

Open **http://127.0.0.1:8000/** in a browser. Each refresh triggers a new generation (unless your client caches; a hard refresh avoids stale HTML).

## How to interact

### Browser

Visit the root URL. Add query parameters to steer copy and model (see below).

### API docs (FastAPI)

With the server running, open **http://127.0.0.1:8000/docs** to see all query parameters, try requests, and copy example URLs.

### Command line

```bash
curl -sS "http://127.0.0.1:8000/?brand=Acme&tone=concise&model=gpt-5-nano" | head
```

## Query parameters

All are optional. Values you pass are escaped before being sent in the prompt (they are instructions to the model, not raw HTML).

| Parameter   | Default | What it does |
|------------|---------|----------------|
| `model`    | `gpt-5.4-mini` | OpenAI chat model id (e.g. `gpt-5-nano` to experiment). |
| `tone`     | `warm and professional` | Voice of the copy. |
| `audience` | `first-time visitors discovering the site` | Who the page should address. |
| `brand`    | — | Organization or product name to mention. |
| `focus`    | — | Theme (launch, docs hub, community, etc.). |
| `cta`      | — | Call-to-action line for the model to weave in naturally. |
| `url`      | — | If set, the model may link to this exact `https://…` URL once. |

Example:

```text
http://127.0.0.1:8000/?brand=My%20Studio&focus=weekly%20updates&cta=Subscribe%20for%20release%20notes
```

## Response and errors

- **Success:** `200` with a full HTML document. The model returns an HTML **fragment** (headings, sections, lists); the app wraps it in a styled page.
- **429:** Rate limited (try again later).
- **502 / 503:** Auth misconfiguration, upstream/API errors, timeouts, or empty model output. The body is still HTML with a short error message.

For production (e.g. **Vercel**), set `OPENAI_API_KEY` in the project environment. This folder includes `vercel.json` for deployment layout; refer to Vercel’s Python runtime docs for any extra steps your account requires.
