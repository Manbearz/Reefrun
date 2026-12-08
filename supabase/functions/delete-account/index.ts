// Prepared for Supabase Edge Functions. Not deployed.
// verify_jwt is false in supabase/config.toml so an expired access token can
// still reach this function. GoTrue auth.getUser performs the cryptographic
// check. The gateway's JWT check would reject that expired token first and
// block receipt recovery.
//
// SUPABASE_SERVICE_ROLE_KEY stays in the function environment. The game never
// receives it. A user id in the body is ignored.
//
// AccountDeletion.server_plan in scripts/account/account_deletion.gd is the
// decision table covered by tools/test_account_deletion.gd. Keep the branches
// below aligned with it.
//
// The receipt table is described in tools/supabase/release_migration_draft.sql.
// Do not create it until the live foreign-key diagnostics are reviewed.

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

type IdentityKind = "valid" | "verified_missing" | "expired" | "invalid" | "absent";

type Plan = {
  status: number;
  deleted: boolean;
  alreadyDeleted: boolean;
  action: "none" | "bind_and_delete" | "finish_receipt";
  targetUser: string;
};

const json = (body: Record<string, unknown>, status = 200): Response =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });

const receiptKeyValid = (key: string): boolean => /^[0-9a-f]{64}$/.test(key);

const serverPlan = (
  identity: IdentityKind,
  userId: string,
  receiptKey: string,
  receiptUser: string,
  receiptConfirmed: boolean,
): Plan => {
  if (!receiptKeyValid(receiptKey)) {
    return { status: 400, deleted: false, alreadyDeleted: false, action: "none", targetUser: "" };
  }
  const hasReceipt = receiptUser !== "";
  if (identity === "valid") {
    if (hasReceipt && receiptUser !== userId) {
      return { status: 403, deleted: false, alreadyDeleted: false, action: "none", targetUser: "" };
    }
    if (hasReceipt && receiptConfirmed) {
      return { status: 200, deleted: true, alreadyDeleted: true, action: "none", targetUser: userId };
    }
    if (hasReceipt) {
      return { status: 200, deleted: true, alreadyDeleted: false, action: "finish_receipt", targetUser: userId };
    }
    return { status: 200, deleted: true, alreadyDeleted: false, action: "bind_and_delete", targetUser: userId };
  }
  if (identity === "verified_missing") {
    if (hasReceipt && receiptUser === userId) {
      return {
        status: 200,
        deleted: true,
        alreadyDeleted: true,
        action: "finish_receipt",
        targetUser: userId,
      };
    }
    return { status: 401, deleted: false, alreadyDeleted: false, action: "none", targetUser: "" };
  }
  if (hasReceipt && receiptConfirmed) {
    return {
      status: 200,
      deleted: true,
      alreadyDeleted: true,
      action: "none",
      targetUser: receiptUser,
    };
  }
  if (hasReceipt) {
    return {
      status: 200,
      deleted: true,
      alreadyDeleted: false,
      action: "finish_receipt",
      targetUser: receiptUser,
    };
  }
  return { status: 401, deleted: false, alreadyDeleted: false, action: "none", targetUser: "" };
};

const payloadSubject = (jwt: string): string => {
  const parts = jwt.split(".");
  if (parts.length !== 3) {
    return "";
  }
  try {
    const padded = parts[1].replace(/-/g, "+").replace(/_/g, "/");
    const parsed = JSON.parse(atob(padded)) as { sub?: unknown };
    return typeof parsed.sub === "string" ? parsed.sub : "";
  } catch {
    return "";
  }
};

const classify = async (
  authClient: SupabaseClient,
  jwt: string,
): Promise<{ kind: IdentityKind; userId: string }> => {
  if (jwt === "") {
    return { kind: "absent", userId: "" };
  }
  const identified = await authClient.auth.getUser(jwt);
  if (!identified.error && identified.data.user) {
    return { kind: "valid", userId: identified.data.user.id };
  }
  const code = identified.error?.code ?? "";
  const message = (identified.error?.message ?? "").toLowerCase();
  // GoTrue returns this only after the signature and expiry have been checked.
  // A generic "not found" message is not this case.
  const verifiedMissing =
    code === "user_not_found" &&
    message.includes("user from sub claim in jwt does not exist");
  if (verifiedMissing) {
    return { kind: "verified_missing", userId: payloadSubject(jwt) };
  }
  if (message.includes("expired")) {
    return { kind: "expired", userId: "" };
  }
  return { kind: "invalid", userId: "" };
};

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return json({ ok: false, deleted: false, reason: "method" }, 405);
  }

  let receiptKey = "";
  try {
    const body = (await req.json()) as { receipt_key?: unknown };
    receiptKey = typeof body.receipt_key === "string" ? body.receipt_key.trim() : "";
  } catch {
    receiptKey = "";
  }
  if (!receiptKeyValid(receiptKey)) {
    return json({ ok: false, deleted: false, reason: "receipt" }, 400);
  }

  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (url === "" || anon === "" || service === "") {
    return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
  }

  const header = req.headers.get("Authorization") ?? "";
  const jwt = header.startsWith("Bearer ") ? header.slice("Bearer ".length).trim() : "";
  const caller = createClient(url, anon, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const identity = await classify(caller, jwt);
  const admin = createClient(url, service, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const existing = await admin
    .from("account_deletion_receipts")
    .select("user_id, confirmed_at")
    .eq("receipt_key", receiptKey)
    .maybeSingle();
  if (existing.error) {
    return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
  }
  const receiptUser = typeof existing.data?.user_id === "string" ? existing.data.user_id : "";
  const receiptConfirmed = Boolean(existing.data?.confirmed_at);
  const plan = serverPlan(identity.kind, identity.userId, receiptKey, receiptUser, receiptConfirmed);
  if (plan.action === "bind_and_delete") {
    const inserted = await admin.from("account_deletion_receipts").insert({
      receipt_key: receiptKey,
      user_id: plan.targetUser,
    });
    if (inserted.error) {
      return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
    }
  }
  if (plan.action === "bind_and_delete" || plan.action === "finish_receipt") {
    const removed = await admin.auth.admin.deleteUser(plan.targetUser);
    if (removed.error) {
      const code = removed.error.code ?? "";
      const message = (removed.error.message ?? "").toLowerCase();
      const already = code === "user_not_found" || message.includes("user from sub claim in jwt does not exist");
      if (!already) {
        return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
      }
    }
    const marked = await admin
      .from("account_deletion_receipts")
      .update({ confirmed_at: new Date().toISOString() })
      .eq("receipt_key", receiptKey)
      .eq("user_id", plan.targetUser);
    if (marked.error) {
      return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
    }
  }
  if (!plan.deleted) {
    return json({ ok: false, deleted: false, reason: "not_authenticated" }, plan.status);
  }
  return json({
    ok: true,
    deleted: true,
    already_deleted: plan.alreadyDeleted,
  });
});
