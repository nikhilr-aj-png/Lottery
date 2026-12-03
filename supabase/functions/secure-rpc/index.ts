import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.8";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const ANON_ALLOWED_RPCS = new Set(["check_username_availability"]);

const AUTH_USER_RPCS = new Set([
  "check_username_availability",
  "buy_lottery_tickets_secure",
  "claim_daily_bonus",
  "debit_virtual_credits",
  "get_daily_reward_status",
  "get_leaderboard_rankings",
  "get_published_monthly_leaderboard_announcement",
  "get_taken_ticket_numbers",
  "get_user_tickets_with_events",
  "process_referral_registration",
  "purchase_vip_membership_secure",
  "request_withdrawal_secure",
  "spin_lucky_wheel",
  "sync_my_vip_expiry_secure",
  "verify_room_entry_secure",
]);

const ADMIN_RPCS = new Set([
  "admin_adjust_user_wallet_secure",
  "admin_delete_event_secure",
  "admin_process_withdrawal_secure",
  "admin_save_event_winning_digits_secure",
  "admin_update_user_player_category_secure",
  "finalize_lottery_draw_secure",
]);

const SUPER_ADMIN_RPCS = new Set([
  "finalize_monthly_leaderboard_competition",
]);

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !supabaseServiceKey) {
    return jsonResponse({ error: "Server configuration incomplete." }, 500);
  }

  const supabaseAdmin = createClient(supabaseUrl, supabaseServiceKey);

  try {
    const body = await req.json();
    const rpcName = typeof body?.rpc === "string" ? body.rpc.trim() : "";
    const rawArgs = body?.args && typeof body.args === "object" && !Array.isArray(body.args) ? { ...body.args } : {};

    const isAllowed =
      AUTH_USER_RPCS.has(rpcName) || ADMIN_RPCS.has(rpcName) || SUPER_ADMIN_RPCS.has(rpcName);
    if (!rpcName || !isAllowed) {
      return jsonResponse({ error: `Unsupported or unauthorized RPC: ${rpcName || "empty"}` }, 403);
    }

    const authHeader = req.headers.get("authorization") || "";
    const bearer = authHeader.replace(/^Bearer\s+/i, "").trim();

    let callerUid: string | null = null;
    let callerRole: "anon" | "authenticated" = "anon";

    if (bearer && bearer.split(".").length === 3) {
      const { data: userData, error: userErr } = await supabaseAdmin.auth.getUser(bearer);
      if (!userErr && userData?.user?.id) {
        callerUid = userData.user.id;
        callerRole = "authenticated";
      }
    }

    if (!callerUid && !ANON_ALLOWED_RPCS.has(rpcName)) {
      return jsonResponse({ error: "Authentication required." }, 401);
    }

    if (ADMIN_RPCS.has(rpcName) || SUPER_ADMIN_RPCS.has(rpcName)) {
      const { data: prof, error: profErr } = await supabaseAdmin
        .from("profiles")
        .select("role")
        .eq("id", callerUid)
        .maybeSingle();

      const role = String(prof?.role || "").toLowerCase();
      if (profErr || !["admin", "super_admin"].includes(role)) {
        return jsonResponse({ error: "Unauthorized: Admin privileges required." }, 403);
      }
      if (SUPER_ADMIN_RPCS.has(rpcName) && role !== "super_admin") {
        return jsonResponse({ error: "Unauthorized: Super Admin privileges required." }, 403);
      }
    }

    if (rpcName === "process_referral_registration" && !rawArgs.p_client_ip) {
      const forwarded = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim();
      if (forwarded) rawArgs.p_client_ip = forwarded;
    }

    const { data, error } = await supabaseAdmin.rpc("secure_rpc_dispatch", {
      p_caller_uid: callerUid,
      p_caller_role: callerRole,
      p_rpc_name: rpcName,
      p_args: rawArgs,
    });

    if (error) {
      return jsonResponse({ error: error.message, code: error.code || "RPC_ERROR" }, 400);
    }

    return jsonResponse({ data }, 200);
  } catch (err) {
    return jsonResponse(
      { error: err instanceof Error ? err.message : "Failed to process secure RPC request." },
      500
    );
  }
});
