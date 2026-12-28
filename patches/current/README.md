# Current changes to the upstream projects

Plain `git diff` of each upstream tree as used for the latest build, taken on 2026-12-28:

- `fex.patch`: FEX (inside Madeira's fork)
- `wine.patch`: Wine (inside Madeira's fork)
- `dxmt.patch`: DXMT (inside Madeira's fork), including the new header files
- `madeira.patch`: Madeira's own iOS files

Apply each inside the matching folder of a Madeira v0.3.3 checkout. The older, smaller patches one level up show the same work in steps.

These are changes to GPL and LGPL code and stay under those licences; see `NOTICE`. Do not send them upstream to FEX-Emu.
