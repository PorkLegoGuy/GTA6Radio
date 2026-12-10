# Vice Radio — Shared Cloudflare Workers AI Vehicle Scanner Backend

Zero-cost serverless backend for the Vice Radio **望尻相机** (`workers/vehicle-scanner/`).
Runs on Cloudflare Workers AI free tier (**10,000 Neurons/day**) with built-in size caps (`<= 1 MB`), rate limiting (`5/min`, `40/day` per device, `1,200/day` global), dynamic security/tracker prompt rules, and zero automatic model retries.

## Quick Deploy

1. Authenticate Wrangler once in your terminal:
   ```bash
   npx wrangler login
   ```
2. Optional: create a KV namespace named `SCAN_LIMITER` (`npx wrangler kv namespace create SCAN_LIMITER`) and add it to `wrangler.jsonc` for multi-POP shared rate-limit persistence (falls back cleanly to per-isolate memory otherwise).
3. Deploy & bind your custom domain:
   ```bash
   cd workers/vehicle-scanner
   npx wrangler deploy
   ```
   Then attach a Custom Domain (`scan.<your-domain>`) under Cloudflare Dashboard → Workers & Pages → `vice-radio-vehicle-scanner` → Settings → Domains & Routes so clients in mainland China connect directly without setting any API key.

## API Contract

- `GET /health` -> `{ ok: true, service: "vice-radio-vehicle-scanner", version: 2 }`
- `POST /api/v2/identify` (alias `POST /identify`)
  - Headers: `Content-Type: application/json`, `X-Device-Id: <uuid>`
  - Request JSON: `{ "imageBase64": "...", "isChinese": true, "currency": "CNY" }`
  - Response JSON: `{ "isVehicle": true, "make": "...", "model": "...", "chassisCode": "...", "years": "...", "accessStatus": "...", "isLockedStatus": true, "securityLevel": "...", "trackerLevel": "...", "estimatedPrice": "...", "distinctiveFeature": "...", "vehicleClass": "..." }` or `{ "isVehicle": false, "reason": "..." }`.
