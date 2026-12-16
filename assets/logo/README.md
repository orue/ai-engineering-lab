# AI-LAB logo

The ◆ from the menu header, split into four tiles. Three are installed stacks, one is an empty slot for the next tool you pick.

| File | Use |
|---|---|
| `ailab-mark-dark.svg`, `ailab-mark-light.svg` | The mark on its rounded square. Dark is Catppuccin Macchiato, light is Latte. |
| `ailab-glyph-dark.svg`, `ailab-glyph-light.svg` | The diamond alone, for places that already have a background. |
| `ailab-lockup-dark.svg`, `ailab-lockup-light.svg` | Mark, name and tagline. The text is outlined, so no font is needed. |
| `favicon.svg` | A simpler mark for 16–32 px: the empty slot is a dim tile, because an outline vanishes that small. The dashboard uses a copy in `dashboard/src/assets/`. |
| `png/` | PNG exports: favicons, a 180 px Apple touch icon, the marks at 512 px and the lockups. |
| `src/` | The lockups with live text (JetBrains Mono, OFL), for editing. |

To outline a lockup after editing it (needs JetBrains Mono installed):

```bash
rsvg-convert -f svg src/ailab-lockup-dark.svg -o ailab-lockup-dark.svg
```

Colors come from the same Catppuccin palettes as the menu and the dashboard: mauve, blue and teal tiles, an overlay-gray slot.
