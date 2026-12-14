# Publishing & Release Verification

Before tagging a KUI release or deploying the static docs site:

1. Run the complete test suite:
   ```bash
   k test tests/
   ```
2. Rebuild all 397 registry JSON manifests, Markdown docs copies, and `llms.txt`:
   ```bash
   k run tools/registry-build/main.k -- build --root .
   ```
3. Enforce `preview = source` and regenerate SHA-256 hashes (`website/public/r/_preview_hashes.json`):
   ```bash
   k run tools/registry-build/main.k -- verify-preview --root .
   ```
4. Export Web DrawList frames and build the bilingual EN/ZH static site.
   ```bash
   ./scripts/build-web.sh
   ./scripts/build-site.sh
   k run tools/site-check/main.k -- website/dist
   ```
5. To run all checks in one command, use the verification script.
   ```bash
   ./scripts/verify-all.sh
   ```
