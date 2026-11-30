# Application

The Agex website: a static site with plain HTML, CSS and JavaScript, and no build step.

```text
application/website/
├── index.html, about.html, products.html, contact.html
├── privacy.html, terms.html, on-the-way.html, 404.html
├── favicon.ico, apple-touch-icon.png
├── css/style.css
├── js/main.js
└── assets/          SVG illustrations
```

Agex, its products, reviews and contact details are placeholders.

## Design

Grey, Obsidian Black, Blaze Orange and Glacier Blue, with hand-drawn doodles. The colours are tokens at the top of `css/style.css`.

| Colour | Token | Used for |
|---|---|---|
| Obsidian Black `#1a1a1a` | `--ink` | Text, outlines, buttons, the logo tile |
| Blaze Orange `#ff5f1f` | `--accent` | Stars, highlights, the logo's crossbar. `--accent-text` (`#c2410c`) is the shade for text. |
| Glacier Blue `#a8d4ec` | `--glacier` | Calm sections and notes (`--glacier-wash`), the order tracker, cloud products, nav hover, focus and selection. `--glacier-text` (`#1d6a96`) is the shade for text. Never for buttons, stars or card shadows. |
| Grey | `--surface-2`, `--line-strong`, `--muted` | Backgrounds, lines, small print |

- **Fonts:** Plus Jakarta Sans for headings and the logo, Inter for body text, IBM Plex Mono for labels.
- **Products:** each category has its own background and filter dot. Cloud (Nimbus, Keystone) is blue, devices (Halo, Fold) are peach, and workplace (Pulse, Mesh) is grey.
- **Doodles:** each shape has an off-register edge. It's orange on the object that carries the logo, and blue on everything else.
- **Logo:** an A with an arched top. Each page's sprite has `i-logo`, the full mark with a blue edge, and `i-logo-small`, without the edge and with a thicker bar, for the 15px scroll marker and the favicon. `favicon.ico` and `apple-touch-icon.png` cover browsers without SVG favicons and iOS home screens.

## Deploy

Ansible copies `website/` to `/var/www/agex` on the web server (see [configuration](../configuration/README.md)). A push to `main` that changes the site deploys it to dev.

| Environment | URL |
|---|---|
| dev | `https://agex-dev.example.com` |
| prod | `https://agex.example.com` |

`example.com` is a placeholder for the domain, set in the `TF_VAR_domain_name` and `TF_VAR_website_hostname` variables of each GitHub environment.

## Preview Locally

```bash
python3 -m http.server 8000 -d application/website
```

Then open http://localhost:8000.
