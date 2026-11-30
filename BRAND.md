# ArrrSync — brand and visual direction

## Identity

- **Product name:** ArrrSync (exact casing, three consecutive lowercase Rs after A).
- **Tagline:** Ship your files.
- **Category:** Native file synchronization for macOS.
- **Meaning:** A playful pirate “Arrr!” combined with rsync, the underlying transfer engine.
- **Positioning:** A lightweight, dependable utility for developers and power users pushing local folders to SSH servers. Professional first, playful second.

Use the name in the application display name, window titles, menu bar menu, About screen, onboarding, README and build product. Do not use ArrSync, arRsync, ARRRSync or Folder Sync as the product name. Use `rsync` for the underlying engine. The older arRsync project exists in the same category; the extra R is intentional differentiation, not evidence of trademark clearance. Check name, trademark, domain and App Store availability before public release; do not invent a publisher or domain.

## Color palette

| Token | Hex | Suggested role |
|---|---|---|
| Deep Navy | `#142C44` | Icon background, brand illustrations, dark nautical accents |
| Ocean Blue | `#287BA5` | Brand accent, decorative highlights |
| Treasure Gold | `#E8B85C` | Small highlights, compass/sail details |
| Sail White | `#F5F2E9` | Icon sails, warm highlights |

Use system colors, typography, controls, selection and semantic status colors for normal app surfaces. Do not force dark navy backgrounds on all windows or override the user's system accent. Adapt brand color usage for light and dark appearances. Verify contrast, focus states and VoiceOver; statuses require text or symbols in addition to color. Gold is decorative, not the sole warning indication.

## Icon direction

Create an original macOS rounded-square app icon featuring a simple stylized sailing ship on a deep navy/ocean background. White sails may subtly form synchronization arrows, with a restrained gold accent. Keep the silhouette legible at small Dock and Finder sizes, with restrained depth and crisp shapes. Give the mainsail a torn lower edge and fly a black Jolly Roger with a white skull and crossed bones. Keep this emblem on the flag. Avoid busy waves, detailed pirate characters, text in the icon, and other apps’ artwork. A simple monochrome ship/sync symbol should serve as the menu bar template image, with active/paused/attention state conveyed accessibly. Provide native asset catalog resources; a documented provisional SF Symbol is acceptable during development. Final artwork is not supplied in this package.

## Language and tone

The nautical theme should appear in branding, onboarding, About, headings, optional success microcopy and small illustrative details. Do not obscure familiar macOS actions. Default to the plain-language labels in UI.md for controls, preferences and diagnostics. Optional themed terms are design guidance, not additional functionality.

| Concept | Themed option | Usage |
|---|---|---|
| Sync jobs | Voyages | Sidebar heading with “Jobs” context |
| Local folder | Home Port | Optional secondary label; retain Local folder |
| Remote server | Destination | Show explicit SSH server and path |
| Sync now | Set Sail | Optional decorative copy; retain Upload Now / explicit approval |
| Activity history | Captain’s Log | Section title paired with Activity or recent activity |
| Connection successful | Clear Seas | Optional celebratory copy after a verified connection |
| Sync complete | Cargo Delivered | Optional celebratory copy only after a successful upload |
| Connection failure | Rough Seas | Optional secondary copy; retain the precise failure reason and remediation |

Never use pirate jokes in security prompts, data-loss warnings, cancellation, authentication failures or destructive confirmations. Never mark a job successful solely because it is watching for changes, queued or partially complete. Avoid exaggerated pirate dialect. Use the exact tagline “Ship your files.” as the primary brand line; other brainstormed taglines are not requirements.

## Scope guardrail

Do not add gamification, animated pirate characters, maps, accounts, cloud services, custom UI frameworks or unrelated features. The theme must not delay or complicate the simple local-to-server workflow. All existing engineering, acceptance and safety requirements remain authoritative.
