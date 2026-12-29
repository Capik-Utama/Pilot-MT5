import { createClient } from "npm:@supabase/supabase-js@2";

const supabaseUrl = Deno.env.get("SUPABASE_URL");
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
if (!supabaseUrl || !serviceKey) throw new Error("Supabase function secrets are not configured");

const admin = createClient(supabaseUrl, serviceKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-mt5-client",
  "Access-Control-Allow-Methods": "GET, POST, PATCH, DELETE, OPTIONS",
  "Cache-Control": "no-store",
};
// Keep status behavior aligned with Express; EA WebRequest may pause briefly during restart.
const ONLINE_WINDOW_MS = 60_000;
const COMMAND_TTL_MS = 45_000;
const actions = new Set(["auto", "manual", "buy", "sell", "close_buy", "close_sell", "close_profit", "close_all", "reset"]);
const trendConfigKeys = new Set([
  "GridDistance", "MaxLevels", "StartLot", "LotMultiplier", "MagicNumber",
  "BasketSL_USD", "TargetProfitUSD", "UseTrailing", "TrailingStartUSD",
  "TrailingStepUSD", "DisplayCurrency", "USDIDRRate", "JamTrading", "JamMulai",
  "JamSelesai",
]);
const hedgingTrapConfigKeys = new Set([
  "TradeComment", "MagicNumber", "InitialPendingDistance", "StartLot",
  "LotMultiplier", "HedgingDistance", "EntryIntervalMinutes", "EntryTimeoutMinutes",
  "TrailingStartPoints", "TrailingLockPoints", "BasketSL_USD", "DisplayCurrency",
  "USDIDRRate", "JamTrading", "JamMulai", "JamSelesai",
]);
const hedgingTrapOnlyKeys = new Set([
  "TradeComment", "InitialPendingDistance", "HedgingDistance", "EntryIntervalMinutes",
  "EntryTimeoutMinutes", "TrailingStartPoints", "TrailingLockPoints",
]);

function validConfig(value: unknown): value is Json {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const entries = Object.entries(value as Json);
  if (!entries.length) return false;
  const configKeys = panelFromEaConfig(value) === "hedgingtrap"
    ? hedgingTrapConfigKeys
    : trendConfigKeys;
  if (entries.length > configKeys.size || entries.some(([key]) => !configKeys.has(key))) return false;
  return entries.every(([key, item]) => {
    if (key === "TradeComment") return typeof item === "string" && item.length >= 1 && item.length <= 64;
    if (key === "JamMulai" || key === "JamSelesai")
      return typeof item === "string" && /^(?:[01]\d|2[0-3]):[0-5]\d$/.test(item);
    if (key === "JamTrading") return typeof item === "boolean";
    if (typeof item !== "number" || !Number.isFinite(item)) return false;
    if (key === "TrailingStartPoints" || key === "TrailingLockPoints")
      return Number.isInteger(item) && item >= 0 && item <= 1_000_000;
    return true;
  });
}
function validEaConfig(value: unknown): value is Json {
  return validConfig(value);
}
function panelFromEaConfig(value: unknown) {
  const config = value as Json | null;
  return config && [...hedgingTrapOnlyKeys].some((key) => Object.hasOwn(config, key))
    ? "hedgingtrap"
    : "trend-by-capik";
}
const activeStatuses = ["queued", "delivered", "accepted"];

type Json = Record<string, unknown>;

function respond(status: number, body?: unknown) {
  return new Response(body === undefined ? null : JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, ...(body === undefined ? {} : { "Content-Type": "application/json" }) },
  });
}

function bearer(req: Request) {
  const header = req.headers.get("authorization") ?? "";
  return header.startsWith("Bearer ") ? header.slice(7).trim() : "";
}

async function sha256(value: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

function randomToken() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function authEmailForUsername(username: string) {
  return `${username.toLowerCase()}@pilot-mt5.local`;
}

async function jsonBody(req: Request): Promise<Json | null> {
  try {
    const value: unknown = await req.json();
    return value && typeof value === "object" && !Array.isArray(value) ? value as Json : null;
  } catch {
    return null;
  }
}

function finite(value: unknown, min: number, max: number): value is number {
  return typeof value === "number" && Number.isFinite(value) && value >= min && value <= max;
}

function sameConfig(expected: unknown, actual: unknown) {
  if (!expected || typeof expected !== "object" || Array.isArray(expected) || !actual || typeof actual !== "object" || Array.isArray(actual)) return false;
  const expectedEntries = Object.entries(expected as Json);
  const actualRecord = actual as Json;
  return expectedEntries.length === Object.keys(actualRecord).length && expectedEntries.every(([key, value]) => {
    const current = actualRecord[key];
    if (typeof value !== typeof current) return false;
    if (typeof value === "number") return Number.isFinite(current) && value === current;
    return (typeof value === "string" || typeof value === "boolean") && value === current;
  });
}

async function dashboardUser(req: Request) {
  const token = bearer(req);
  if (!token) return null;
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) return null;
  return data.user;
}

function temporaryPassword() {
  const bytes = crypto.getRandomValues(new Uint8Array(24));
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

async function authenticateEa(req: Request) {
  const token = bearer(req);
  if (token.length < 40 || token.length > 128) return null;
  const tokenHash = await sha256(token);
  const { data, error } = await admin.from("mt5_accounts").select("id,owner_id,label,poll_interval_ms,ea_mode,ea_panel,minimum_balance_set,basket_tp_set,pending_orders")
    .eq("token_hash", tokenHash).maybeSingle();
  if (error || !data) return null;
  return data;
}

async function writeEvent(command: { id: string; account_id: string; owner_id: string; requested_by_user_id?: string }, status: string, message: string | null = null) {
  const { error } = await admin.from("mt5_command_events").insert({
    command_id: command.id,
    account_id: command.account_id,
    owner_id: command.owner_id,
    requested_by_user_id: command.requested_by_user_id ?? null,
    status,
    message,
  });
  if (error) throw error;
}

async function handleDashboard(req: Request, path: string) {
  const user = await dashboardUser(req);
  if (!user) return respond(401, { error: "Sesi Supabase tidak valid. Silakan masuk lagi." });
  const { data: access, error: accessError } = await admin.from("pilot_user_access")
    .select("user_id,owner_id,email,access_role").eq("user_id", user.id).maybeSingle();
  if (accessError) return respond(500, { error: "Hak akses pengguna tidak dapat diperiksa." });
  if (!access) return respond(403, { error: "Akses MT5 Pilot belum didaftarkan oleh owner." });

  if (path === "/dashboard/session" && req.method === "GET") {
    return respond(200, {
      user: { id: access.user_id, email: access.email },
      role: access.access_role,
      ownerId: access.owner_id,
    });
  }

  if (path === "/dashboard/account-order" && (req.method === "GET" || req.method === "PATCH")) {
    let allowedAccountIds: string[];
    if (access.access_role === "staff") {
      const { data: assignments, error: assignmentError } = await admin.from("pilot_user_account_access")
        .select("account_id").eq("user_id", user.id).eq("owner_id", access.owner_id).limit(25);
      if (assignmentError) return respond(500, { error: "Daftar akun staff gagal dibaca." });
      allowedAccountIds = (assignments ?? []).map((row) => String(row.account_id));
    } else {
      const { data: accounts, error: accountError } = await admin.from("mt5_accounts")
        .select("id").eq("owner_id", access.owner_id).order("created_at", { ascending: true }).limit(25);
      if (accountError) return respond(500, { error: "Daftar akun gagal dibaca." });
      allowedAccountIds = (accounts ?? []).map((row) => String(row.id));
    }
    const allowed = new Set(allowedAccountIds);
    if (req.method === "GET") {
      const { data: preference, error: preferenceError } = await admin.from("pilot_user_preferences")
        .select("account_order").eq("user_id", user.id).maybeSingle();
      if (preferenceError) return respond(500, { error: "Urutan kartu gagal dibaca." });
      const accountOrder = Array.isArray(preference?.account_order)
        ? preference.account_order.filter((id: unknown): id is string => typeof id === "string" && allowed.has(id))
        : [];
      return respond(200, { account_order: accountOrder });
    }
    const body = await jsonBody(req);
    const requestedOrder = body?.accountOrder;
    if (!Array.isArray(requestedOrder) || requestedOrder.length > 25 || requestedOrder.some((id) => typeof id !== "string")) {
      return respond(400, { error: "Urutan kartu tidak valid." });
    }
    const accountOrder = [...new Set(requestedOrder as string[])];
    if (accountOrder.some((id) => !allowed.has(id))) {
      return respond(400, { error: "Urutan berisi akun yang tidak dapat diakses." });
    }
    const { error: saveError } = await admin.from("pilot_user_preferences").upsert({
      user_id: user.id,
      account_order: accountOrder,
      updated_at: new Date().toISOString(),
    });
    if (saveError) return respond(500, { error: "Urutan kartu gagal disimpan." });
    return respond(200, { ok: true, account_order: accountOrder });
  }

  if (path === "/dashboard/logs" && req.method === "GET") {
    const { data: commands, error: commandError } = await admin.from("mt5_commands").select(
      "id,account_id,action,status,result_message,created_at,completed_at,requested_by_user_id",
    ).eq("owner_id", access.owner_id).order("created_at", { ascending: false }).limit(200);
    if (commandError) return respond(500, { error: "Log aktivitas tidak dapat dimuat." });
    const accountIds = [...new Set((commands ?? []).map((command) => command.account_id))];
    const userIds = [...new Set((commands ?? []).map((command) => command.requested_by_user_id).filter(Boolean))];
    const [accountsResult, usersResult] = await Promise.all([
      accountIds.length ? admin.from("mt5_accounts").select("id,label").eq("owner_id", access.owner_id).in("id", accountIds).limit(25) : Promise.resolve({ data: [], error: null }),
      userIds.length ? admin.from("pilot_user_access").select("user_id,email,access_role").eq("owner_id", access.owner_id).in("user_id", userIds).limit(100) : Promise.resolve({ data: [], error: null }),
    ]);
    if (accountsResult.error || usersResult.error) return respond(500, { error: "Detail log aktivitas tidak dapat dimuat." });
    const labels = new Map((accountsResult.data ?? []).map((account) => [account.id, account.label]));
    const actors = new Map((usersResult.data ?? []).map((item) => [item.user_id, { name: item.email, role: item.access_role }]));
    return respond(200, { logs: (commands ?? []).map((command) => ({
      ...command,
      account_label: labels.get(command.account_id) ?? "Akun EA",
      actor_name: actors.get(command.requested_by_user_id)?.name ?? "Sistem",
      actor_role: actors.get(command.requested_by_user_id)?.role ?? "system",
    })) });
  }

  if (path === "/dashboard/users" && req.method === "GET") {
    if (access.access_role !== "owner") return respond(403, { error: "Hanya owner yang dapat mengelola pengguna." });
    const { data, error } = await admin.from("pilot_user_access")
      .select("user_id,email,access_role,created_at")
      .eq("owner_id", user.id).in("access_role", ["read_only", "staff"])
      .order("created_at", { ascending: true }).limit(100);
    if (error) return respond(500, { error: "Daftar pengguna tidak dapat dimuat." });
    const userIds = (data ?? []).map((item) => item.user_id);
    let assignments: Json[] = [];
    if (userIds.length) {
      const { data: rows, error: assignmentError } = await admin.from("pilot_user_account_access")
        .select("user_id,account_id").eq("owner_id", user.id).in("user_id", userIds).limit(2_500);
      if (assignmentError) return respond(500, { error: "Hak akses akun staff tidak dapat dimuat." });
      assignments = rows ?? [];
    }
    const { data: accounts, error: accountsError } = await admin.from("mt5_accounts")
      .select("id,label").eq("owner_id", user.id).order("created_at", { ascending: true }).limit(25);
    if (accountsError) return respond(500, { error: "Daftar akun tidak dapat dimuat." });
    const labels = new Map((accounts ?? []).map((account) => [account.id, account.label]));
    return respond(200, { users: (data ?? []).map((item) => {
      const accountIds = assignments.filter((row) => row.user_id === item.user_id).map((row) => String(row.account_id));
      return { ...item, account_ids: accountIds, account_labels: accountIds.map((id) => labels.get(id)).filter(Boolean) };
    }) });
  }

  if (path === "/dashboard/users" && req.method === "POST") {
    if (access.access_role !== "owner" || access.owner_id !== user.id) {
      return respond(403, { error: "Hanya owner utama yang dapat mendaftarkan pengguna." });
    }
    const body = await jsonBody(req);
    const username = typeof body?.username === "string" ? body.username.trim().toLowerCase() : "";
    const password = typeof body?.password === "string" ? body.password : "";
    const requestedRole = body?.accessRole === "staff" ? "staff" : body?.accessRole === "read_only" ? "read_only" : "";
    const accountIds = Array.isArray(body?.accountIds) && body.accountIds.every((id) => typeof id === "string")
      ? [...new Set(body.accountIds as string[])] : [];
    if (!requestedRole) return respond(400, { error: "Pilih role read-only atau staff." });
    if (!/^[a-z0-9][a-z0-9._-]{2,39}$/.test(username)) {
      return respond(400, { error: "Nama pengguna harus 3–40 karakter: huruf, angka, titik, garis bawah, atau tanda hubung." });
    }
    if (password.length < 8 || password.length > 128) return respond(400, { error: "Password harus berisi 8–128 karakter." });
    if (requestedRole === "staff" && (accountIds.length < 1 || accountIds.length > 25)) {
      return respond(400, { error: "Pilih minimal satu akun untuk staff (maksimal 25)." });
    }
    if (requestedRole === "read_only" && accountIds.length) return respond(400, { error: "Akun khusus hanya dapat dipilih untuk role staff." });
    if (requestedRole === "staff") {
      const { data: validAccounts, error: accountError } = await admin.from("mt5_accounts")
        .select("id").eq("owner_id", user.id).in("id", accountIds).limit(25);
      if (accountError) return respond(500, { error: "Akun staff tidak dapat divalidasi." });
      if ((validAccounts ?? []).length !== accountIds.length) return respond(400, { error: "Pilihan mencakup akun yang bukan milik owner." });
    }
    const authEmail = authEmailForUsername(username);
    const { data: created, error: createError } = await admin.auth.admin.createUser({
      email: authEmail,
      password,
      email_confirm: true,
      app_metadata: { pilot_role: requestedRole, pilot_provisioned_by: "owner" },
      user_metadata: { username },
    });
    if (createError || !created.user) {
      console.error("[mt5-api] owner user creation failed", createError?.message ?? "unknown");
      return respond(409, { error: "Akun tidak dapat dibuat. Pastikan nama pengguna belum dipakai." });
    }
    const { error: roleError } = await admin.from("pilot_user_access").insert({
      user_id: created.user.id,
      owner_id: user.id,
      email: username,
      access_role: requestedRole,
    });
    if (roleError) {
      await admin.auth.admin.deleteUser(created.user.id);
      console.error("[mt5-api] owner user role assignment failed", roleError.message);
      return respond(500, { error: "Role pengguna gagal disimpan; akun baru dibatalkan." });
    }
    if (requestedRole === "staff") {
      const { error: assignmentError } = await admin.from("pilot_user_account_access").insert(
        accountIds.map((accountId) => ({ user_id: created.user.id, owner_id: user.id, account_id: accountId })),
      );
      if (assignmentError) {
        await admin.auth.admin.deleteUser(created.user.id);
        console.error("[mt5-api] staff account assignment failed", assignmentError.message);
        return respond(500, { error: "Pilihan akun staff gagal disimpan; akun baru dibatalkan." });
      }
    }
    return respond(201, { user: { id: created.user.id, username, access_role: requestedRole, account_ids: accountIds } });
  }

  const accountAccessMatch = path.match(/^\/dashboard\/users\/([0-9a-f-]{36})$/i);
  if (accountAccessMatch && req.method === "PATCH") {
    if (access.access_role !== "owner" || access.owner_id !== user.id) return respond(403, { error: "Hanya owner utama yang dapat mengubah akses pengguna." });
    const targetUserId = accountAccessMatch[1];
    if (targetUserId === user.id) return respond(400, { error: "Akses owner tidak dapat diubah melalui pengelolaan staff." });
    const body = await jsonBody(req);
    const requestedRole = body?.accessRole === "staff" ? "staff" : body?.accessRole === "read_only" ? "read_only" : "";
    const accountIds = Array.isArray(body?.accountIds) && body.accountIds.every((id) => typeof id === "string")
      ? [...new Set(body.accountIds as string[])] : [];
    if (!requestedRole) return respond(400, { error: "Pilih role read-only atau staff." });
    if (requestedRole === "staff" && (accountIds.length < 1 || accountIds.length > 25)) return respond(400, { error: "Pilih minimal satu akun untuk staff." });
    const { data: target, error: targetError } = await admin.from("pilot_user_access").select("user_id")
      .eq("user_id", targetUserId).eq("owner_id", user.id).in("access_role", ["read_only", "staff"]).maybeSingle();
    if (targetError || !target) return respond(404, { error: "Pengguna tidak ditemukan." });
    if (requestedRole === "staff") {
      const { data: validAccounts, error: accountError } = await admin.from("mt5_accounts")
        .select("id").eq("owner_id", user.id).in("id", accountIds).limit(25);
      if (accountError) return respond(500, { error: "Akun staff tidak dapat divalidasi." });
      if ((validAccounts ?? []).length !== accountIds.length) return respond(400, { error: "Pilihan mencakup akun yang bukan milik owner." });
    }
    const { error: updateError } = await admin.from("pilot_user_access").update({ access_role: requestedRole })
      .eq("user_id", targetUserId).eq("owner_id", user.id);
    if (updateError) return respond(500, { error: "Role pengguna tidak dapat diperbarui." });
    const { error: deleteError } = await admin.from("pilot_user_account_access").delete().eq("user_id", targetUserId).eq("owner_id", user.id);
    if (deleteError) return respond(500, { error: "Akses akun lama tidak dapat diperbarui." });
    if (requestedRole === "staff") {
      const { error: insertError } = await admin.from("pilot_user_account_access").insert(
        accountIds.map((accountId) => ({ user_id: targetUserId, owner_id: user.id, account_id: accountId })),
      );
      if (insertError) return respond(500, { error: "Akses akun staff tidak dapat disimpan." });
    }
    return respond(200, { ok: true });
  }

  const accountMatch = path.match(/^\/dashboard\/accounts\/([0-9a-f-]{36})$/i);
  if (accountMatch && req.method === "PATCH") {
    if (access.access_role !== "owner" || access.owner_id !== user.id) return respond(403, { error: "Hanya owner yang dapat mengganti nama kartu." });
    const body = await jsonBody(req);
    const label = typeof body?.label === "string" ? body.label.trim() : "";
    if (label.length < 1 || label.length > 80) return respond(400, { error: "Nama kartu harus berisi 1–80 karakter." });
    const { data, error } = await admin.from("mt5_accounts").update({ label, updated_at: new Date().toISOString() })
      .eq("id", accountMatch[1]).eq("owner_id", user.id).select("id,label").maybeSingle();
    if (error) return respond(500, { error: "Nama kartu tidak dapat disimpan." });
    if (!data) return respond(404, { error: "Akun tidak ditemukan." });
    return respond(200, { account: data });
  }

  if (accountMatch && req.method === "DELETE") {
    if (access.access_role !== "owner" || access.owner_id !== user.id) return respond(403, { error: "Hanya owner yang dapat menghapus EA dari Pilot." });
    const body = await jsonBody(req);
    const password = typeof body?.password === "string" ? body.password : "";
    if (!password || password.length > 1_024 || !user.email) return respond(400, { error: "Masukkan sandi login yang valid." });
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    if (!anonKey) return respond(500, { error: "Verifikasi sandi belum dikonfigurasi di server." });
    let passwordCheck: Response;
    try {
      passwordCheck = await fetch(`${supabaseUrl}/auth/v1/token?grant_type=password`, {
        method: "POST",
        headers: { apikey: anonKey, Authorization: `Bearer ${anonKey}`, "Content-Type": "application/json" },
        body: JSON.stringify({ email: user.email, password }),
      });
    } catch {
      return respond(503, { error: "Layanan verifikasi sandi tidak tersedia. Coba lagi." });
    }
    const verified = passwordCheck.ok ? await passwordCheck.json().catch(() => null) : null;
    if (!verified?.user?.id || verified.user.id !== user.id) return respond(403, { error: "Sandi login tidak cocok." });
    const { data: account, error: lookupError } = await admin.from("mt5_accounts").select("id,label")
      .eq("id", accountMatch[1]).eq("owner_id", user.id).maybeSingle();
    if (lookupError) return respond(500, { error: "Akun tidak dapat diperiksa sebelum dihapus." });
    if (!account) return respond(404, { error: "Akun tidak ditemukan." });
    const { error: deleteError } = await admin.from("mt5_accounts").delete().eq("id", account.id).eq("owner_id", user.id);
    if (deleteError) return respond(500, { error: "EA tidak dapat dihapus dari Pilot." });
    return respond(200, { ok: true, label: account.label, message: "EA dihapus dari Pilot. EA di terminal MT5 tidak dihentikan." });
  }

  if (path === "/dashboard/tokens" && req.method === "GET") {
    if (access.access_role !== "owner" || access.owner_id !== user.id) return respond(403, { error: "Hanya owner yang dapat melihat token." });
    const { data, error } = await admin.from("mt5_accounts")
      .select("id,label,token_hint,telemetry_received,last_seen_at,created_at")
      .eq("owner_id", user.id).order("created_at", { ascending: false }).limit(25);
    if (error) return respond(500, { error: "Daftar token gagal dibaca." });
    const now = Date.now();
    return respond(200, { tokens: (data ?? []).map((row) => ({
      id: row.id,
      label: row.label,
      token_hint: row.token_hint,
      used: Boolean(row.telemetry_received || row.last_seen_at),
      online: Boolean(row.last_seen_at && now - Date.parse(row.last_seen_at) <= ONLINE_WINDOW_MS),
      created_at: row.created_at,
    })) });
  }

  if (path === "/dashboard/tokens" && req.method === "POST") {
    if (access.access_role !== "owner" || access.owner_id !== user.id) return respond(403, { error: "Hanya owner yang dapat membuat token." });
    const body = await jsonBody(req);
    const count = body?.count;
    if (typeof count !== "number" || !Number.isInteger(count) || count < 1 || count > 10) {
      return respond(400, { error: "Jumlah token harus antara 1 dan 10." });
    }
    const { count: existingCount, error: countError } = await admin.from("mt5_accounts")
      .select("id", { count: "exact", head: true }).eq("owner_id", user.id);
    if (countError) return respond(500, { error: "Jumlah token belum dapat diperiksa." });
    const available = 10 - (existingCount ?? 0);
    if (count > available) return respond(429, { error: `Maksimal ${available} token lagi dapat dibuat.` });
    const generated = Array.from({ length: count }, () => {
      const token = randomToken();
      return {
        id: crypto.randomUUID(),
        owner_id: user.id,
        label: `Token-${token.slice(-8)}`,
        token_hash: "",
        token_hint: token.slice(-8),
        ea_mode: "manual",
        running: false,
        token,
      };
    });
    for (const item of generated) item.token_hash = await sha256(item.token);
    const { error: insertError } = await admin.from("mt5_accounts").insert(generated.map(({ token, ...row }) => row));
    if (insertError) return respond(500, { error: "Token gagal dibuat." });
    return respond(201, { tokens: generated.map((item) => ({
      id: item.id,
      label: item.label,
      token_hint: item.token_hint,
      token: item.token,
      used: false,
      online: false,
      created_at: new Date().toISOString(),
    })) });
  }

  if (path === "/dashboard/accounts" && req.method === "GET") {
    let allowedAccountIds: string[] | null = null;
    if (access.access_role === "staff") {
      const { data: assignments, error: assignmentError } = await admin.from("pilot_user_account_access")
        .select("account_id").eq("user_id", user.id).eq("owner_id", access.owner_id).limit(25);
      if (assignmentError) return respond(500, { error: "Daftar akun staff gagal dibaca." });
      allowedAccountIds = (assignments ?? []).map((row) => String(row.account_id));
      if (!allowedAccountIds.length) return respond(200, { accounts: [] });
    }
    const accountColumns = "id,label,broker_account_name,mt5_login,server_name,currency,token_hint,is_cent_account,display_currency,display_rate,telemetry_received,balance,equity,max_dd_buy,max_dd_sell,ea_panel,minimum_balance_set,basket_sl_set,basket_sl_type,basket_tp_set,daily_target_set,max_float_buy,max_float_sell,running_float,open_positions,pending_orders,ea_status,running,ea_mode,profit,floating_profit,latency_ms,last_seen_at,poll_interval_ms,created_at";
    let accountQuery = admin.from("mt5_accounts").select(access.access_role === "owner" ? `${accountColumns},ea_config` : accountColumns)
      .eq("owner_id", access.owner_id).or("telemetry_received.eq.true,last_seen_at.not.is.null").order("created_at", { ascending: true }).limit(25);
    if (allowedAccountIds) accountQuery = accountQuery.in("id", allowedAccountIds);
    const { data: accounts, error } = await accountQuery;
    if (error) return respond(500, { error: "Data akun gagal dibaca." });
    const accountIds = (accounts ?? []).map((account) => account.id);
    let commands: Json[] = [];
    if (accountIds.length) {
      const { data, error: commandError } = await admin.from("mt5_commands").select(
        "id,account_id,action,status,result_message,created_at,expires_at",
      ).eq("owner_id", access.owner_id).in("account_id", accountIds).order("created_at", { ascending: false }).limit(50);
      if (commandError) return respond(500, { error: "Status perintah gagal dibaca." });
      commands = data ?? [];
    }
    const now = Date.now();
    return respond(200, {
      accounts: (accounts ?? []).map((account) => ({
        ...account,
        connection_status: account.last_seen_at && now - Date.parse(account.last_seen_at) <= ONLINE_WINDOW_MS ? "online" : "offline",
        commands: commands.filter((command) => command.account_id === account.id).slice(0, 5).map((command) => ({
          ...command,
          status: command.status === "delivered" && Date.parse(String(command.expires_at)) <= now ? "expired" : command.status,
        })),
      })),
    });
  }

  if (path === "/dashboard/accounts" && req.method === "POST") {
    if (access.access_role !== "owner") return respond(403, { error: "Aksi ini hanya tersedia untuk owner." });
    const body = await jsonBody(req);
    const label = typeof body?.label === "string" ? body.label.trim() : "";
    if (label.length < 1 || label.length > 80) return respond(400, { error: "Nama akun harus berisi 1–80 karakter." });
    const { count, error: countError } = await admin.from("mt5_accounts").select("id", { count: "exact", head: true }).eq("owner_id", user.id);
    if (countError) return respond(500, { error: "Akun belum dapat dibuat." });
    if ((count ?? 0) >= 10) return respond(429, { error: "Batas 10 akun koneksi tercapai." });
    const token = randomToken();
    const row = {
      owner_id: user.id,
      label,
      token_hash: await sha256(token),
      token_hint: token.slice(-8),
      ea_mode: "manual",
      running: false,
    };
    const { data, error } = await admin.from("mt5_accounts").insert(row).select("id,label,token_hint,created_at").single();
    if (error || !data) return respond(500, { error: "Akun koneksi gagal dibuat." });
    return respond(201, { account: data, token });
  }

  const pollingMatch = path.match(/^\/dashboard\/accounts\/([0-9a-f-]{36})\/polling$/i);
  if (pollingMatch && req.method === "PATCH") {
    if (access.access_role !== "owner") return respond(403, { error: "Pengaturan polling hanya tersedia untuk owner." });
    const body = await jsonBody(req);
    const intervalMs = body?.intervalMs;
    if (intervalMs !== 500 && intervalMs !== 1000 && intervalMs !== 2000) {
      return respond(400, { error: "Interval polling harus 500, 1000, atau 2000 ms." });
    }
    const { data: account, error } = await admin.from("mt5_accounts")
      .update({ poll_interval_ms: intervalMs, updated_at: new Date().toISOString() })
      .eq("id", pollingMatch[1]).eq("owner_id", user.id).select("id,poll_interval_ms").maybeSingle();
    if (error) return respond(500, { error: "Interval polling gagal disimpan." });
    if (!account) return respond(404, { error: "Akun tidak ditemukan." });
    return respond(200, { pollIntervalMs: account.poll_interval_ms });
  }

  const configMatch = path.match(/^\/dashboard\/accounts\/([0-9a-f-]{36})\/config$/i);
  if (configMatch && req.method === "POST") {
    if (access.access_role !== "owner") return respond(403, { error: "Aksi ini hanya tersedia untuk owner." });
    const body = await jsonBody(req);
    const config = body?.config;
    if (!validConfig(config)) return respond(400, { error: "Konfigurasi EA tidak valid atau berisi parameter yang tidak dikenal." });
    const accountId = configMatch[1];
    const { data: account, error: accountError } = await admin.from("mt5_accounts")
      .select("id,owner_id,last_seen_at,ea_mode").eq("id", accountId).eq("owner_id", user.id).maybeSingle();
    if (accountError || !account) return respond(404, { error: "Akun tidak ditemukan." });
    if (!account.last_seen_at || Date.now() - Date.parse(account.last_seen_at) > ONLINE_WINDOW_MS) return respond(409, { error: "EA offline atau heartbeat sudah kedaluwarsa." });
    const { data: pending, error: pendingError } = await admin.from("mt5_commands").select("id")
      .eq("account_id", accountId).in("status", activeStatuses).gt("expires_at", new Date().toISOString()).limit(1);
    if (pendingError) return respond(500, { error: "Antrean konfigurasi gagal diperiksa." });
    if (pending?.length) return respond(409, { error: "Masih ada perintah yang belum selesai." });
    const expiresAt = new Date(Date.now() + COMMAND_TTL_MS).toISOString();
    const { data: command, error: commandError } = await admin.from("mt5_commands")
      .insert({ account_id: accountId, owner_id: user.id, action: "config", payload: config, status: "queued", expires_at: expiresAt })
      .select("id,action,status,created_at,expires_at").single();
    if (commandError || !command) return respond(500, { error: "Konfigurasi gagal dimasukkan ke antrean." });
    const { error: updateError } = await admin.from("mt5_accounts").update({ ea_config: config, updated_at: new Date().toISOString() }).eq("id", accountId).eq("owner_id", user.id);
    if (updateError) { await admin.from("mt5_commands").delete().eq("id", command.id); return respond(500, { error: "Konfigurasi gagal disimpan ke Supabase." }); }
    try { await writeEvent({ id: command.id, account_id: accountId, owner_id: user.id }, "queued"); }
    catch { await admin.from("mt5_commands").delete().eq("id", command.id); return respond(500, { error: "Jejak audit gagal ditulis; konfigurasi dibatalkan." }); }
    let restoreModeCommand = null;
    if (account.ea_mode === "auto") {
      const restoreMode = {
        account_id: accountId, owner_id: user.id, requested_by_user_id: user.id,
        action: "auto", status: "queued", expires_at: new Date(Date.now() + COMMAND_TTL_MS).toISOString(),
      };
      const { data: autoCommand, error: autoError } = await admin.from("mt5_commands")
        .insert(restoreMode).select("id,action,status,created_at,expires_at").single();
      if (autoError || !autoCommand) {
        return respond(201, { command, warning: "Konfigurasi masuk antrean, tetapi pemulihan mode AUTO belum berhasil dibuat." });
      }
      try {
        await writeEvent({ id: autoCommand.id, account_id: accountId, owner_id: user.id, requested_by_user_id: user.id }, "queued");
        restoreModeCommand = autoCommand;
      } catch {
        await admin.from("mt5_commands").delete().eq("id", autoCommand.id);
        return respond(201, { command, warning: "Konfigurasi masuk antrean, tetapi jejak pemulihan mode AUTO gagal ditulis." });
      }
    }
    return respond(201, { command, restoreModeCommand });
  }

  const commandMatch = path.match(/^\/dashboard\/accounts\/([0-9a-f-]{36})\/commands$/i);
  if (commandMatch && req.method === "POST") {
    if (!["owner", "staff"].includes(access.access_role)) return respond(403, { error: "Role ini tidak dapat mengirim perintah EA." });
    const body = await jsonBody(req);
    const action = typeof body?.action === "string" ? body.action : "";
    if (!actions.has(action)) return respond(400, { error: "Jenis perintah tidak dikenal." });
    const accountId = commandMatch[1];
    const { data: account, error: accountError } = await admin.from("mt5_accounts")
      .select("id,owner_id,last_seen_at").eq("id", accountId).eq("owner_id", access.owner_id).maybeSingle();
    if (accountError || !account) return respond(404, { error: "Akun tidak ditemukan." });
    if (access.access_role === "staff") {
      const { data: assignment, error: assignmentError } = await admin.from("pilot_user_account_access").select("account_id")
        .eq("user_id", user.id).eq("owner_id", account.owner_id).eq("account_id", accountId).maybeSingle();
      if (assignmentError) return respond(500, { error: "Izin akun staff tidak dapat diperiksa." });
      if (!assignment) return respond(403, { error: "Staff tidak memiliki akses ke akun ini." });
    }
    if (!account.last_seen_at || Date.now() - Date.parse(account.last_seen_at) > ONLINE_WINDOW_MS) {
      return respond(409, { error: "EA offline atau heartbeat sudah kedaluwarsa." });
    }
    const command = { account_id: accountId, owner_id: account.owner_id, requested_by_user_id: user.id, action, status: "queued", expires_at: new Date(Date.now() + COMMAND_TTL_MS).toISOString() };
    const { data, error } = await admin.from("mt5_commands").insert(command).select("id,action,status,created_at,expires_at").single();
    if (error || !data) return respond(500, { error: "Perintah gagal dimasukkan ke antrean." });
    try {
      await writeEvent({ id: data.id, account_id: accountId, owner_id: account.owner_id, requested_by_user_id: user.id }, "queued");
    } catch {
      await admin.from("mt5_commands").delete().eq("id", data.id);
      return respond(500, { error: "Jejak audit gagal ditulis; perintah dibatalkan." });
    }
    return respond(201, { command: data });
  }

  return respond(404, { error: "Rute dashboard tidak ditemukan." });
}

async function handleEa(req: Request, path: string) {
  const account = await authenticateEa(req);
  if (!account) return respond(401, { error: "Token EA tidak valid." });

  if (path === "/telemetry" && req.method === "POST") {
    const body = await jsonBody(req);
    const requiredNumbers = ["balance", "equity", "maxDdBuy", "maxDdSell", "profit", "floatingProfit"] as const;
    const panelNumbers = ["basketSlSet", "dailyTargetSet", "maxFloatBuy", "maxFloatSell", "runningFloat"] as const;
    if (!body || requiredNumbers.some((key) => !finite(body[key], -1e12, 1e15)) ||
      panelNumbers.some((key) => !finite(body[key], -1e12, 1e15)) ||
      (body.eaConfig !== undefined && !validEaConfig(body.eaConfig)) ||
      (body.openPositions !== undefined && (!Number.isInteger(body.openPositions) || Number(body.openPositions) < 0 || Number(body.openPositions) > 1e6)) ||
      (body.pendingOrders !== undefined && (!Number.isInteger(body.pendingOrders) || Number(body.pendingOrders) < 0 || Number(body.pendingOrders) > 1e6)) ||
      (body.minimumBalanceSet !== undefined && !finite(body.minimumBalanceSet, 0, 1e15)) ||
      (body.basketTpSet !== undefined && !finite(body.basketTpSet, -1e12, 1e15)) ||
      (body.eaPanel !== undefined && (typeof body.eaPanel !== "string" || body.eaPanel.length > 32)) ||
      (body.eaStatus !== undefined && (typeof body.eaStatus !== "string" || body.eaStatus.length > 80)) ||
      (typeof body.basketSlType !== "string" || !["money", "percent"].includes(body.basketSlType)) ||
      typeof body.running !== "boolean" ||
      typeof body.isCentAccount !== "boolean" ||
      typeof body.displayCurrency !== "string" || !["USD", "CENT", "IDR"].includes(body.displayCurrency) ||
      !finite(body.displayRate, 0.0001, 1e9) ||
      !["auto", "manual"].includes(String(body.eaMode)) ||
      typeof body.currency !== "string" || !/^[A-Z]{3,8}$/.test(body.currency) ||
      typeof body.accountName !== "string" || body.accountName.length > 120 ||
      (body.login !== undefined && (!Number.isSafeInteger(body.login) || Number(body.login) < 0)) ||
      (body.serverName !== undefined && (typeof body.serverName !== "string" || body.serverName.length > 120)) ||
      (body.latencyMs !== undefined && !finite(body.latencyMs, 0, 60_000))) {
      return respond(400, { error: "Payload telemetri tidak valid." });
    }
    let syncEaConfig = false;
    if (body.eaConfig !== undefined) {
      const { data: pendingConfig, error: pendingConfigError } = await admin.from("mt5_commands").select("id,account_id,owner_id,requested_by_user_id,status,payload")
        .eq("account_id", account.id).eq("action", "config").in("status", activeStatuses)
        .limit(1);
      if (pendingConfigError) return respond(500, { error: "Status konfigurasi EA tidak dapat diperiksa." });
      const configCommand = pendingConfig?.[0];
      if (!configCommand) {
        syncEaConfig = true;
      } else if (sameConfig(configCommand.payload, body.eaConfig)) {
        const completedAt = new Date().toISOString();
        const { error: verifyError } = await admin.from("mt5_commands").update({
          status: "succeeded", completed_at: completedAt, result_message: "Konfigurasi terverifikasi melalui telemetry EA.",
        }).eq("id", configCommand.id).in("status", ["delivered", "accepted"]);
        if (verifyError) return respond(500, { error: "Konfigurasi EA terverifikasi, tetapi status command gagal diperbarui." });
        await writeEvent(configCommand, "succeeded", "Konfigurasi terverifikasi melalui telemetry EA.");
        syncEaConfig = true;
      }
    }
    const now = new Date().toISOString();
    const telemetryUpdate: Json = {
      broker_account_name: body.accountName,
      mt5_login: body.login ?? null,
      server_name: body.serverName ?? null,
      is_cent_account: body.isCentAccount,
      display_currency: body.displayCurrency,
      display_rate: body.displayRate,
      telemetry_received: true,
      balance: body.balance,
      equity: body.equity,
      max_dd_buy: body.maxDdBuy,
      max_dd_sell: body.maxDdSell,
      ea_panel: body.eaPanel ?? (body.eaConfig !== undefined ? panelFromEaConfig(body.eaConfig) : account.ea_panel ?? "trend-by-capik"),
      minimum_balance_set: body.minimumBalanceSet ?? account.minimum_balance_set ?? 0,
      basket_sl_set: body.basketSlSet,
      basket_sl_type: body.basketSlType,
      basket_tp_set: body.basketTpSet ?? account.basket_tp_set ?? 0,
      daily_target_set: body.dailyTargetSet,
      max_float_buy: body.maxFloatBuy,
      max_float_sell: body.maxFloatSell,
      running_float: body.runningFloat,
      open_positions: body.openPositions ?? 0,
      pending_orders: body.pendingOrders ?? account.pending_orders ?? 0,
      ea_status: body.eaStatus ?? (body.running ? "ACTIVE" : "MANUAL"),
      running: body.running,
      ea_mode: body.eaMode,
      profit: body.profit,
      floating_profit: body.floatingProfit,
      currency: body.currency,
      latency_ms: body.latencyMs ?? null,
      last_seen_at: now,
      updated_at: now,
    };
    if (syncEaConfig) telemetryUpdate.ea_config = body.eaConfig;
    const { error } = await admin.from("mt5_accounts").update(telemetryUpdate).eq("id", account.id);
    if (error) return respond(500, { error: "Telemetri tidak dapat disimpan." });
    return respond(200, { ok: true, serverTime: now });
  }

  // The EA polls this endpoint with POST so it can send its local interval
  // preferences in the request body. Keep GET compatibility for older EAs.
  if (path === "/commands/next" && ["GET", "POST"].includes(req.method)) {
    const now = new Date();
    const { data: commands, error } = await admin.from("mt5_commands").select("id,owner_id,account_id,action,status,expires_at,payload")
      .eq("account_id", account.id).in("status", ["queued", "delivered"])
      .order("created_at", { ascending: true }).limit(10);
    if (error) return respond(500, { error: "Antrean tidak dapat dibaca." });
    const command = (commands ?? []).find((item) => item.status === "queued" || Date.parse(item.expires_at) > now.getTime());
    if (!command) return respond(200, { commandId: "", action: "", payload: null, pollIntervalMs: account.poll_interval_ms ?? 1000, eaMode: account.ea_mode ?? "manual" });
    let responseExpiresAt = command.expires_at;
    if (command.status === "queued") {
      responseExpiresAt = new Date(now.getTime() + COMMAND_TTL_MS).toISOString();
      const { data: updated, error: updateError } = await admin.from("mt5_commands").update({ status: "delivered", delivered_at: now.toISOString(), expires_at: responseExpiresAt })
        .eq("id", command.id).eq("status", "queued").select("id").maybeSingle();
      if (updateError) return respond(500, { error: "Perintah tidak dapat diambil." });
      if (!updated) return respond(200, { commandId: "", action: "", payload: null, pollIntervalMs: account.poll_interval_ms ?? 1000, eaMode: account.ea_mode ?? "manual" });
      await writeEvent(command, "delivered");
    }
    return respond(200, { commandId: command.id, action: command.action, payload: command.payload ?? null, expiresAt: responseExpiresAt, pollIntervalMs: account.poll_interval_ms ?? 1000, eaMode: account.ea_mode ?? "manual" });
  }

  const ackMatch = path.match(/^\/commands\/([0-9a-f-]{36})\/ack$/i);
  if (ackMatch && req.method === "POST") {
    const body = await jsonBody(req);
    const status = typeof body?.status === "string" ? body.status : "";
    const message = typeof body?.message === "string" ? body.message.slice(0, 500) : null;
    if (!body || !["accepted", "succeeded", "failed"].includes(status)) return respond(400, { error: "Status acknowledgement tidak valid." });
    const { data: command, error } = await admin.from("mt5_commands").select("id,owner_id,account_id,requested_by_user_id,action,payload,status,expires_at")
      .eq("id", ackMatch[1]).eq("account_id", account.id).maybeSingle();
    if (error || !command) return respond(404, { error: "Perintah tidak ditemukan." });
    if (["succeeded", "failed", "expired"].includes(command.status)) return respond(200, { ok: true, status: command.status });
    if (command.status !== "accepted" && Date.parse(command.expires_at) <= Date.now()) {
      const expiredAt = new Date().toISOString();
      await admin.from("mt5_commands").update({ status: "expired", completed_at: expiredAt, result_message: "Acknowledgement terlambat." }).eq("id", command.id);
      await writeEvent(command, "expired", "Acknowledgement terlambat.");
      return respond(410, { error: "Perintah kedaluwarsa." });
    }
    const allowed = status === "accepted"
      ? ["queued", "delivered"].includes(command.status)
      : ["delivered", "accepted"].includes(command.status);
    if (!allowed && status !== command.status) return respond(409, { error: "Transisi status perintah tidak valid." });
    if (command.action === "config" && status === "succeeded") {
      return respond(200, { ok: true, status: command.status, message: "Menunggu telemetry EA untuk verifikasi konfigurasi." });
    }
    const now = new Date().toISOString();
    const persistedMode = status === "succeeded" && command.action === "auto"
      ? "auto"
      : ["manual", "close_buy", "close_sell", "close_profit", "close_all"].includes(command.action) && (status === "succeeded" || status === "failed")
        ? "manual"
        : null;
    if (persistedMode) {
      const { error: modeError } = await admin.from("mt5_accounts")
        .update({ ea_mode: persistedMode, updated_at: now }).eq("id", account.id);
      if (modeError) return respond(500, { error: "Mode EA tidak dapat disimpan." });
    }
    const update: Json = { status, result_message: message };
    if (status === "succeeded" || status === "failed") update.completed_at = now;
    const { error: updateError } = await admin.from("mt5_commands").update(update).eq("id", command.id);
    if (updateError) return respond(500, { error: "Acknowledgement tidak dapat disimpan." });
    await writeEvent(command, status, message);
    return respond(200, { ok: true, status });
  }

  return respond(404, { error: "Rute EA tidak ditemukan." });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const url = new URL(req.url);
  const marker = "/functions/v1/mt5-api";
  const index = url.pathname.indexOf(marker);
  const route = url.searchParams.get("route");
  const rawPath = route ?? (index >= 0 ? url.pathname.slice(index + marker.length) || "/" : url.pathname);
  const path = rawPath.startsWith("/") ? rawPath : `/${rawPath}`;
  try {
    if (path.startsWith("/dashboard/")) return await handleDashboard(req, path);
    return await handleEa(req, path);
  } catch (error) {
    console.error("[mt5-api] request failed", error instanceof Error ? error.message : "unknown error");
    return respond(500, { error: "Permintaan gagal diproses." });
  }
});
