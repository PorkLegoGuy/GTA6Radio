interface KVNamespaceLike {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, options?: { expirationTtl?: number }): Promise<void>;
}

interface Env {
  AI: {
    run(model: string, input: Record<string, unknown>): Promise<unknown>;
  };
  SCAN_LIMITER?: KVNamespaceLike;
  SCANNER_TOKEN?: string;
}

interface IdentifyRequestBody {
  imageBase64?: string;
  isChinese?: boolean;
  currency?: "CNY" | "TWD" | "USD" | string;
}

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization, X-Device-Id, X-Scanner-Client",
};

const MODEL_CHAIN = [
  "@cf/mistralai/mistral-small-3.1-24b-instruct",
  "@cf/meta/llama-4-scout-17b-16e-instruct",
];

const MAX_BASE64_CHARS = 1_450_000;
const PER_MINUTE_LIMIT = 5;
const PER_DAY_DEVICE_LIMIT = 40;
const GLOBAL_DAY_LIMIT = 1_200;

// In-isolate fallback counter when KV namespace SCAN_LIMITER is not attached.
const isolateCounters = new Map<string, { count: number; expiresAtMs: number }>();

async function incrementCounter(
  env: Env,
  key: string,
  ttlSeconds: number
): Promise<number> {
  if (env.SCAN_LIMITER) {
    try {
      const raw = await env.SCAN_LIMITER.get(key);
      const next = (raw ? parseInt(raw, 10) || 0 : 0) + 1;
      await env.SCAN_LIMITER.put(key, String(next), { expirationTtl: Math.max(60, ttlSeconds) });
      return next;
    } catch {
      // Fall back safely to isolate counter if KV quota or binding throws
    }
  }
  const now = Date.now();
  const entry = isolateCounters.get(key);
  if (!entry || entry.expiresAtMs <= now) {
    isolateCounters.set(key, { count: 1, expiresAtMs: now + ttlSeconds * 1000 });
    if (isolateCounters.size > 2000) {
      for (const [k, v] of isolateCounters.entries()) {
        if (v.expiresAtMs <= now) isolateCounters.delete(k);
      }
    }
    return 1;
  }
  entry.count += 1;
  return entry.count;
}

async function checkRateLimits(
  request: Request,
  env: Env,
  isChinese: boolean
): Promise<Response | null> {
  const now = new Date();
  const dayKey = now.toISOString().slice(0, 10);
  const minBucket = Math.floor(now.getTime() / 60_000);
  const ip = (request.headers.get("CF-Connecting-IP") ?? "unknown").trim();
  const devRaw = (request.headers.get("X-Device-Id") ?? "").trim().slice(0, 64);
  const caller = devRaw ? `${ip}:${devRaw}` : ip;

  const [minCount, dayCount, globalCount] = await Promise.all([
    incrementCounter(env, `m:${minBucket}:${caller}`, 90),
    incrementCounter(env, `d:${dayKey}:${caller}`, 86_400),
    incrementCounter(env, `g:${dayKey}`, 86_400),
  ]);

  if (globalCount > GLOBAL_DAY_LIMIT) {
    return Response.json(
      {
        error: "daily_quota_reached",
        detail: isChinese
          ? "今日公共识车额度已达上限，请明日再试或配置自定义后端。"
          : "Shared daily scanner quota reached. Try again tomorrow.",
      },
      { status: 429, headers: CORS_HEADERS }
    );
  }
  if (minCount > PER_MINUTE_LIMIT) {
    return Response.json(
      {
        error: "rate_limited_minute",
        detail: isChinese
          ? `操作过于频繁（每分钟限 ${PER_MINUTE_LIMIT} 次），请稍候再扫。`
          : `Rate limit exceeded (${PER_MINUTE_LIMIT}/min). Please wait a moment.`,
      },
      { status: 429, headers: CORS_HEADERS }
    );
  }
  if (dayCount > PER_DAY_DEVICE_LIMIT) {
    return Response.json(
      {
        error: "rate_limited_day",
        detail: isChinese
          ? `今日个人识车次数已达上限（${PER_DAY_DEVICE_LIMIT} 次/天），请明日再试。`
          : `Daily device limit reached (${PER_DAY_DEVICE_LIMIT}/day).`,
      },
      { status: 429, headers: CORS_HEADERS }
    );
  }
  return null;
}

function currencySymbol(currency: string): string {
  switch (currency.toUpperCase()) {
    case "TWD":
      return "NT$";
    case "USD":
      return "$";
    default:
      return "¥";
  }
}

function buildPrompt(isChinese: boolean, currency: string): string {
  const sym = currencySymbol(currency);
  const langLabel = isChinese ? "Simplified Chinese" : "concise English";
  return [
    'Inspect whether the main subject clearly shows a real vehicle or scale/die-cast/LEGO car model.',
    'If it does NOT show a vehicle or toy car (e.g. keyboard, desk, charger, person, cup, food, dark/blank screen), return ONLY: {"v":0}',
    'If vehicle/toy car, return ONE-LINE raw JSON (no markdown) with exact schema:',
    `{"v":1,"l":0,"mk":"OEM_BRAND_UPPERCASE","md":"MODEL_UPPERCASE","ch":"CHASSIS_OR_SPEC","yr":"YYYY-YYYY","sc":1,"tr":1,"pr":"${sym}280,000","ft":"4-8 word feature in ${langLabel}","cl":"body style in ${langLabel}"}`,
    'Rules:',
    '- l: 1 if ANY headlight, LED DRL, taillight, lightbar, or brake light is glowing/lit; 0 if all lamps are unlit/dark.',
    '- sc: 0=pre-1998 classic/economy/bike, 1=1998-2017 mainstream, 2=2018+ EV/luxury/sports.',
    '- tr: 0=pre-1998/economy/bike/toy, 1=mainstream, 2=EV/luxury/flagship.',
    `- pr: realistic full-size vehicle price formatted in ${currency} with ${sym}.`,
  ].join("\n");
}

function extractRawText(result: unknown): string {
  if (typeof result === "string") return result;
  if (!result || typeof result !== "object") return "";
  const obj = result as Record<string, unknown>;
  if (typeof obj.response === "string") return obj.response;
  if (obj.response && typeof obj.response === "object") {
    return JSON.stringify(obj.response);
  }
  const choices = obj.choices;
  if (Array.isArray(choices) && choices.length > 0) {
    const first = choices[0] as Record<string, unknown>;
    const msg = first.message as Record<string, unknown> | undefined;
    if (msg && typeof msg.content === "string") return msg.content;
  }
  return JSON.stringify(obj);
}

function extractJSONObject(rawText: string): Record<string, unknown> | null {
  const cleaned = rawText
    .replace(/```json/gi, "")
    .replace(/```/g, "")
    .trim();
  const start = cleaned.indexOf("{");
  const end = cleaned.lastIndexOf("}");
  if (start === -1 || end <= start) return null;
  try {
    const parsed = JSON.parse(cleaned.slice(start, end + 1));
    return parsed && typeof parsed === "object" ? (parsed as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    if (request.method === "GET" && (url.pathname === "/health" || url.pathname === "/")) {
      return Response.json(
        {
          ok: true,
          service: "vice-radio-vehicle-scanner",
          version: 4,
          models: MODEL_CHAIN,
          rateLimits: {
            perMinute: PER_MINUTE_LIMIT,
            perDayDevice: PER_DAY_DEVICE_LIMIT,
            globalDay: GLOBAL_DAY_LIMIT,
          },
        },
        { headers: CORS_HEADERS }
      );
    }

    const isIdentifyPath =
      url.pathname === "/api/v2/identify" ||
      url.pathname === "/identify" ||
      url.pathname === "/";
    if (request.method !== "POST" || !isIdentifyPath) {
      return Response.json(
        { error: "Not Found. Use POST /api/v2/identify" },
        { status: 404, headers: CORS_HEADERS }
      );
    }

    if (env.SCANNER_TOKEN) {
      const auth = request.headers.get("Authorization") ?? "";
      if (auth !== `Bearer ${env.SCANNER_TOKEN}`) {
        return Response.json(
          { error: "Unauthorized" },
          { status: 401, headers: CORS_HEADERS }
        );
      }
    }

    let body: IdentifyRequestBody;
    try {
      body = (await request.json()) as IdentifyRequestBody;
    } catch {
      return Response.json(
        { error: "Invalid JSON body" },
        { status: 400, headers: CORS_HEADERS }
      );
    }

    const isChinese = body.isChinese ?? true;
    const rawBase64 = (body.imageBase64 ?? "").trim();
    if (!rawBase64) {
      return Response.json(
        { error: "Missing imageBase64" },
        { status: 400, headers: CORS_HEADERS }
      );
    }
    if (rawBase64.length > MAX_BASE64_CHARS) {
      return Response.json(
        {
          error: "payload_too_large",
          detail: isChinese ? "上传图片超过 1 MB 上限，请重新压缩后再试" : "Image exceeds 1 MB limit",
        },
        { status: 413, headers: CORS_HEADERS }
      );
    }

    const rateBlocked = await checkRateLimits(request, env, isChinese);
    if (rateBlocked) {
      return rateBlocked;
    }

    const dataURI = rawBase64.startsWith("data:")
      ? rawBase64
      : `data:image/jpeg;base64,${rawBase64}`;
    const currency = (body.currency ?? "CNY").toUpperCase();
    const prompt = buildPrompt(isChinese, currency);

    const messages = [
      {
        role: "user",
        content: [
          { type: "text", text: prompt },
          { type: "image_url", image_url: { url: dataURI } },
        ],
      },
    ];

    let parsed: Record<string, unknown> | null = null;
    let lastError = "";
    let usedModel = "";

    for (const model of MODEL_CHAIN) {
      try {
        const aiOutput = await env.AI.run(model, {
          messages,
          max_tokens: 160,
          temperature: 0.05,
        });
        const rawText = extractRawText(aiOutput);
        const candidate = extractJSONObject(rawText);
        if (candidate) {
          parsed = candidate;
          usedModel = model;
          break;
        }
        lastError = `Unparseable output from ${model}`;
      } catch (err) {
        lastError = err instanceof Error ? err.message : String(err);
      }
    }

    if (!parsed) {
      return Response.json(
        {
          error: "vision_unavailable",
          detail: isChinese ? "公共识车模型暂时繁忙，请稍后再试" : "Vision models unavailable right now",
          upstream: lastError,
        },
        { status: 503, headers: CORS_HEADERS }
      );
    }

    const compactV = parsed.v;
    const compactMake = typeof parsed.mk === "string" ? parsed.mk.trim().toUpperCase() : undefined;
    const compactModel = typeof parsed.md === "string" ? parsed.md.trim().toUpperCase() : undefined;
    const verboseMake = typeof parsed.make === "string" ? parsed.make.trim().toUpperCase() : undefined;
    const resolvedMakeUpper = compactMake || verboseMake || "";
    const isUnknownPlaceholder =
      !resolvedMakeUpper ||
      resolvedMakeUpper === "UNKNOWN" ||
      resolvedMakeUpper === "NONE" ||
      resolvedMakeUpper === "N/A" ||
      resolvedMakeUpper === "NOT_A_VEHICLE" ||
      (compactModel === "UNKNOWN" && (parsed.pr === "¥0" || parsed.pr === "$0" || parsed.pr === "NT$0"));
    const isNegV = compactV === 0 || compactV === false || String(compactV) === "0" || String(compactV).toLowerCase() === "false";
    const isVehFlag = parsed.isVehicle;
    const isVehicle = !isNegV && isVehFlag !== false && String(isVehFlag).toLowerCase() !== "false" && !isUnknownPlaceholder;

    if (!isVehicle) {
      const reasonStr = typeof parsed.reason === "string" && parsed.reason.trim()
        ? parsed.reason.trim()
        : (isChinese ? "未检测到车辆 · 请将准星对准真车或车模" : "Subject is not a vehicle or scale car model");
      return Response.json(
        { isVehicle: false, reason: reasonStr, providerModel: usedModel },
        { status: 200, headers: CORS_HEADERS }
      );
    }

    const rawLight = parsed.l ?? parsed.lightsOn;
    const lightsOn = rawLight === 1 || rawLight === true || String(rawLight) === "1" || String(rawLight).toLowerCase() === "true";
    const rawAccess = typeof parsed.accessStatus === "string" ? parsed.accessStatus : "";
    const unlocked = lightsOn || (rawLight == null && (parsed.isLockedStatus === false || /解锁|未上锁|unlock/i.test(rawAccess)));

    const scVal = parsed.sc;
    const scTier = typeof scVal === "number" ? scVal : parseInt(String(scVal ?? ""), 10);
    const resolvedSecurity = typeof parsed.securityLevel === "string" && parsed.securityLevel.trim()
      ? parsed.securityLevel.trim()
      : (scTier === 0 ? (isChinese ? "基础锁" : "BASIC")
        : scTier === 2 ? (isChinese ? "高级防盗" : "IMMOBILIZER")
        : (isChinese ? "有警报" : "ALARMED"));

    const trVal = parsed.tr;
    const trTier = typeof trVal === "number" ? trVal : parseInt(String(trVal ?? ""), 10);
    const resolvedTracker = typeof parsed.trackerLevel === "string" && parsed.trackerLevel.trim()
      ? parsed.trackerLevel.trim()
      : (trTier === 0 ? (isChinese ? "无" : "NONE")
        : trTier === 2 ? (isChinese ? "卫星追踪" : "SATELLITE")
        : (isChinese ? "标准" : "STANDARD"));

    const strOr = (a: unknown, b: unknown, def: string): string => {
      for (const cand of [a, b]) {
        if (typeof cand === "string" && cand.trim()) return cand.trim();
      }
      return def;
    };

    const expanded = {
      isVehicle: true,
      lightsOn: unlocked,
      make: strOr(parsed.make, parsed.mk, "UNKNOWN").toUpperCase(),
      model: strOr(parsed.model, parsed.md, "VEHICLE").toUpperCase(),
      chassisCode: strOr(parsed.chassisCode, parsed.ch, "SPEC"),
      years: strOr(parsed.years, parsed.yr, "2020-2026"),
      accessStatus: unlocked ? (isChinese ? "已解锁" : "UNLOCKED") : (isChinese ? "已上锁" : "LOCKED"),
      isLockedStatus: !unlocked,
      securityLevel: resolvedSecurity,
      trackerLevel: resolvedTracker,
      estimatedPrice: strOr(parsed.estimatedPrice, parsed.pr, `${currencySymbol(currency)}280,000`),
      distinctiveFeature: strOr(parsed.distinctiveFeature, parsed.ft, isChinese ? "金属漆面车身" : "Metallic Finish"),
      vehicleClass: strOr(parsed.vehicleClass, parsed.cl, isChinese ? "乘用车" : "Passenger Car"),
      providerModel: usedModel,
    };

    return Response.json(expanded, { status: 200, headers: CORS_HEADERS });
  },
};
