# AI tools and the Knowledge Base

Status: approved 2027-01-02.

## Intent

Bring what ITFlow's website does with AI to the phone, and add screens to
read, write and edit Knowledge Base articles.

## Approaches

- **Ask the ITFlow server, through the web login (picked).** The website's
  editors use `agent/ajax.php?ai_*`. The server keeps the AI key, checks the
  role's Use AI permission, takes passwords out and records what it cost.
- Calling an AI provider from the phone: needs a key on every phone and skips
  all of the above.
- A new v1 API for AI: would work with only an API key, but every server would
  need an update first.

The Knowledge Base has a v1 API (`kb_articles`), so it works with only an API
key. Articles are written in Markdown, as on the website.

## Design

1. Ticket: an AI tools button with Summarize, Suggest category and priority,
   Write up as a document and Write up for the Knowledge Base. A suggestion
   waiting on the ticket shows as a card to apply or dismiss.
2. Reply: Draft writes the reply from the ticket, or from the notes already
   typed. It never posts. Undo puts back what was there.
3. Reword: a menu of the server's own tones, and translate.
4. Client: a briefing for 30, 90 or 365 days, which can be saved as a document.
5. Documents and articles: Review lists what to fix.
6. Each button shows only when the server's own page offers the same thing.
   Servers from before October 2026 keep plain Reword.
7. An article in rich text is turned into Markdown by the server only when its
   text is edited. That needs the web login. Its other fields don't.

## Left out

The quote and invoice writer and the invoice line (the app doesn't edit
either), and document templates (an admin job).

## Testing

Fake server tests for the client and screens, then the live suite on the
throwaway ITFlow with a stand-in AI provider on that server.
