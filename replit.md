# POS Resto Bar

## Run on Replit
- Press **Run** to start the **Start application** workflow.
- The workflow runs `python3 server.py` and serves the existing `index.html` on `0.0.0.0:5000`.
- Open Preview to use the demo. Python's standard library is sufficient; there are no package dependencies or required secrets.
- The server serves only `/` and `/index.html`, not project files.

## Existing demo limitations
- This is a Spanish-language, single-page restaurant/bar POS demo.
- Sample tables, orders, kitchen/bar tickets, and sales are stored in the browser's local storage, not in a shared database.
- Separate browsers/devices do not share changes. Clearing browser storage removes saved demo data.
- Payment actions record demo sales; they do not process real payments.
- Google Fonts requires internet access; system fonts are available as a fallback.

## Scope
Keep the existing plain HTML/CSS/JavaScript structure. The Python server is only for serving the demo, not an application backend.
