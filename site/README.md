# claire-language.com — static mini-site

Self-contained static landing page for **CLAIRE / XL Claire**.
No build step, no external JS/CSS dependency.

## Files

- `index.html` — landing page (language, features, code, ecosystem, quick start)
- `assets/style.css` — dark "tech" theme, responsive
- `assets/main.js` — progressive reveal animation
- `CNAME` — `claire-language.com`

## Preview locally

```bash
cd site
python3 -m http.server 8080
# open http://localhost:8080
```

## Deploy

### Option A — GitHub Pages via GitHub Actions (used by this repository)

The workflow `.github/workflows/pages.yml` builds a Pages artifact containing:

- `/` — this landing page (`site/`)
- `/manual/` — the generated HTML manual (`docs/`)

Enable Pages with **Settings → Pages → Build and deployment → GitHub Actions**
(or `gh api -X PUT repos/<owner>/<repo>/pages -f build_type=workflow`). The
`CNAME` file already points to `claire-language.com`.

DNS at the registrar / provider:

- `A` records for the apex `claire-language.com` → GitHub Pages IPs
  (`185.199.108.153`, `185.199.109.153`, `185.199.110.153`, `185.199.111.153`)
- `AAAA` records (optional):
  `2606:50c0:8000::153`, `2606:50c0:8001::153`,
  `2606:50c0:8002::153`, `2606:50c0:8003::153`
- `www` → CNAME to `<user>.github.io` (optional)

Then enable HTTPS / "Enforce HTTPS" in the repository Pages settings.

> Note: the existing `origin/gh-pages` branch currently hosts the generated HTML
> manual at its root. If the landing page replaces that branch root, keep the
> manual available at a sub-path (e.g. `/manual/`) or keep the manual on its
> current GitHub Pages URL and point the landing page to it.

### Option B — Cloudflare Pages / Netlify / static host

Publish the `site/` directory as the site root; add the custom domain
`claire-language.com` in the hosting dashboard and follow its DNS instructions.
