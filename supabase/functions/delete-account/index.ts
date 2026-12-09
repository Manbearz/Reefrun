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
// The receipt table is created by tools/supabase/production_release_migration.sql.
// Confirmed rows keep the hash and clear user_id. Hashes older than 180 days
// are deleted. Unconfirmed rows are not deleted on a timer. receipt_absent
// does not clear the device.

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

const sha256Hex = async (text: string): Promise<string> => {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
};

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
  const hasReceipt = receiptUser !== "" || receiptConfirmed;
  if (identity === "valid") {
    if (hasReceipt && receiptUser !== "" && receiptUser !== userId) {
      return { status: 403, deleted: false, alreadyDeleted: false, action: "none", targetUser: "" };
    }
    if (hasReceipt && receiptConfirmed) {
      return { status: 200, deleted: true, alreadyDeleted: true, action: "none", targetUser: userId };
    }
    if (hasReceipt) {
      return {
        status: 200,
        deleted: true,
        alreadyDeleted: false,
        action: "finish_receipt",
        targetUser: receiptUser === "" ? userId : receiptUser,
      };
    }
    return { status: 200, deleted: true, alreadyDeleted: false, action: "bind_and_delete", targetUser: userId };
  }
  if (identity === "verified_missing") {
    if (hasReceipt && receiptConfirmed) {
      return { status: 200, deleted: true, alreadyDeleted: true, action: "none", targetUser: "" };
    }
    if (hasReceipt && receiptUser === userId) {
      return {
        status: 200,
        deleted: true,
        alreadyDeleted: false,
        action: "finish_receipt",
        targetUser: userId,
      };
    }
    return { status: 401, deleted: false, alreadyDeleted: false, action: "none", targetUser: "" };
  }
  if (hasReceipt && receiptConfirmed) {
    return { status: 200, deleted: true, alreadyDeleted: true, action: "none", targetUser: "" };
  }
  if (hasReceipt && receiptUser !== "") {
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
  const receiptHash = await sha256Hex(receiptKey);
  const retentionCutoff = new Date(Date.now() - 180 * 24 * 60 * 60 * 1000).toISOString();
  const aged = await admin
    .from("account_deletion_receipts")
    .delete()
    .lt("confirmed_at", retentionCutoff);
  if (aged.error) {
    return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
  }
  const existing = await admin
    .from("account_deletion_receipts")
    .select("user_id, confirmed_at")
    .eq("receipt_hash", receiptHash)
    .maybeSingle();
  if (existing.error) {
    return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
  }
  const receiptUser = typeof existing.data?.user_id === "string" ? existing.data.user_id : "";
  const receiptConfirmed = Boolean(existing.data?.confirmed_at);
  const plan = serverPlan(identity.kind, identity.userId, receiptKey, receiptUser, receiptConfirmed);
  if (plan.action === "bind_and_delete") {
    const inserted = await admin.from("account_deletion_receipts").insert({
      receipt_hash: receiptHash,
      user_id: plan.targetUser,
    });
    if (inserted.error) {
      if ((inserted.error.code ?? "") !== "23505") {
        return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
      }
      const raced = await admin
        .from("account_deletion_receipts")
        .select("user_id, confirmed_at")
        .eq("receipt_hash", receiptHash)
        .maybeSingle();
      if (raced.error || !raced.data) {
        return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
      }
      if (raced.data.confirmed_at) {
        return json({ ok: true, deleted: true, already_deleted: true });
      }
      if (raced.data.user_id !== plan.targetUser) {
        return json({ ok: false, deleted: false, reason: "not_authenticated" }, 403);
      }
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
      .update({ confirmed_at: new Date().toISOString(), user_id: null })
      .eq("receipt_hash", receiptHash);
    if (marked.error) {
      return json({ ok: false, deleted: false, reason: "unavailable" }, 503);
    }
  }
  if (!plan.deleted) {
    const reason = existing.data ? "not_authenticated" : "receipt_absent";
    return json({ ok: false, deleted: false, reason }, plan.status);
  }
  return json({
    ok: true,
    deleted: true,
    already_deleted: plan.alreadyDeleted,
  });
});
