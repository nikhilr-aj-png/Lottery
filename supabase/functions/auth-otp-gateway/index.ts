import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.8";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-idempotency-key",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type OtpAction = "signup" | "resend_signup" | "recovery";

function jsonResponse(payload: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function getClientIp(req: Request): string {
  const xff = req.headers.get("x-forwarded-for");
  if (xff) {
    const first = xff.split(",")[0]?.trim();
    if (first) return first;
  }
  return (
    req.headers.get("cf-connecting-ip") ||
    req.headers.get("x-real-ip") ||
    "unknown-client"
  ).trim();
}

const COMMON_WEAK_PASSWORDS = new Set([
  "12345678",
  "123456789",
  "1234567890",
  "password",
  "password1",
  "password123",
  "qwerty123",
  "qwertyuiop",
  "00000000",
  "11111111",
  "admin123",
  "letmein1",
]);

function validateSignupPassword(password: string): string | null {
  if (!password || password.length < 8) {
    return "Password must be at least 8 characters long.";
  }
  const normalized = password.trim().toLowerCase();
  if (COMMON_WEAK_PASSWORDS.has(normalized) || /^(.)\1{7,}$/.test(password)) {
    return "Please choose a stronger password (avoid common or repeated-character passwords).";
  }
  return null;
}

function mapFriendlyAuthError(status: number, rawMessage: string, errorCode?: string): {
  userMessage: string;
  failureCategory: string;
  retryAfterSeconds: number;
} {
  const lower = `${rawMessage || ""} ${errorCode || ""}`.toLowerCase();

  if (status === 429 || lower.includes("rate limit") || lower.includes("over_email_send_rate_limit") || lower.includes("for security purposes")) {
    const secMatch = lower.match(/after\s+(\d+)\s+second/);
    const waitSecs = secMatch ? Math.max(15, Number(secMatch[1])) : 60;
    return {
      userMessage: `Please wait ${waitSecs} seconds before requesting another verification code.`,
      failureCategory: "provider_rate_limit",
      retryAfterSeconds: waitSecs,
    };
  }

  if (lower.includes("smtp") || lower.includes("mail") || lower.includes("connect") || status >= 500) {
    return {
      userMessage: "Verification email service is temporarily unavailable. Please wait a minute and try again.",
      failureCategory: "transient_smtp_error",
      retryAfterSeconds: 60,
    };
  }

  if (lower.includes("already registered") || lower.includes("already exists")) {
    return {
      userMessage: "This email is already registered. Please sign in or use Google Login.",
      failureCategory: "already_registered",
      retryAfterSeconds: 0,
    };
  }

  if (
    lower.includes("weak_password") ||
    (lower.includes("password") && (lower.includes("least") || lower.includes("should") || lower.includes("must") || lower.includes("character") || lower.includes("weak")))
  ) {
    const cleanMsg = rawMessage.trim();
    return {
      userMessage: cleanMsg && cleanMsg.length <= 240 ? cleanMsg : "Password does not meet security requirements. Please use at least 8 characters.",
      failureCategory: "validation_error",
      retryAfterSeconds: 0,
    };
  }

  return {
    userMessage: "Unable to send verification code right now. Please check your email address and try again.",
    failureCategory: "permanent_auth_error",
    retryAfterSeconds: 0,
  };
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ success: false, error: "Method not allowed." }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? req.headers.get("apikey") ?? "";

  if (!supabaseUrl || !supabaseServiceKey || !supabaseAnonKey) {
    return jsonResponse({ success: false, error: "Authentication service configuration incomplete." }, 500);
  }

  const supabaseAdmin = createClient(supabaseUrl, supabaseServiceKey);

  try {
    const body = await req.json();
    const rawAction = String(body?.action || "").trim().toLowerCase();
    const action: OtpAction | null =
      rawAction === "signup" || rawAction === "resend_signup" || rawAction === "recovery"
        ? rawAction
        : null;

    if (!action) {
      return jsonResponse({ success: false, error: "Unsupported OTP action." }, 400);
    }

    const email = String(body?.email || "").trim().toLowerCase();
    const password = typeof body?.password === "string" ? body.password : "";
    const username = typeof body?.username === "string" ? body.username.trim() : "";
    const idempotencyKey = String(
      req.headers.get("x-idempotency-key") || body?.idempotencyKey || ""
    ).trim();
    const sourceEnv = String(body?.sourceEnv || Deno.env.get("APP_ENV") || "production").trim().toLowerCase();
    const dryRun = Boolean(body?.dryRun);
    const clientIp = getClientIp(req);
    const clientFp = `${clientIp}|${String(body?.clientFingerprint || "").slice(0, 64)}`;

    if (action === "signup") {
      const passwordErr = validateSignupPassword(password);
      if (passwordErr) {
        return jsonResponse({
          success: false,
          reasonCode: "INVALID_PASSWORD",
          retryAfterSeconds: 0,
          error: passwordErr,
        }, 400);
      }
    }

    // 1. Enforce authoritative Postgres guard (synthetic/domain block, QA isolation, 60s cooldown, hourly/IP rate limits, idempotency)
    const { data: guard, error: guardErr } = await supabaseAdmin.rpc("request_otp_dispatch_guard", {
      p_email: email,
      p_operation: action,
      p_idempotency_key: idempotencyKey || null,
      p_source_env: sourceEnv,
      p_client_fp: clientFp,
      p_trigger_source: "edge_auth_otp_gateway",
      p_dry_run: dryRun,
    });

    if (guardErr || !guard) {
      console.error("OTP guard RPC failure:", guardErr?.message);
      return jsonResponse({
        success: false,
        error: "Security verification service unavailable. Please try again in a moment.",
      }, 503);
    }

    if (!guard.allowed) {
      const status =
        guard.sandbox
          ? 200
          : guard.reason_code === "COOLDOWN_ACTIVE" ||
              guard.reason_code === "EMAIL_RATE_LIMIT_EXCEEDED" ||
              guard.reason_code === "IP_RATE_LIMIT_EXCEEDED"
            ? 429
            : 400;

      return jsonResponse({
        success: false,
        blocked: true,
        sandbox: Boolean(guard.sandbox),
        deduplicated: Boolean(guard.deduplicated),
        reasonCode: guard.reason_code,
        retryAfterSeconds: Number(guard.retry_after_seconds || 0),
        logId: guard.log_id,
        error: guard.error || "OTP request blocked by security policy.",
      }, status);
    }

    // 2. Single controlled dispatch to Supabase GoTrue (no blind retry storms)
    let authEndpoint = `${supabaseUrl}/auth/v1/signup`;
    let authPayload: Record<string, unknown> = {};

    if (action === "signup") {
      const displayName = username || (email.includes("@") ? email.split("@")[0] : "user");
      authEndpoint = `${supabaseUrl}/auth/v1/signup`;
      authPayload = {
        email,
        password,
        data: {
          username: displayName,
          full_name: displayName,
        },
      };
    } else if (action === "resend_signup") {
      authEndpoint = `${supabaseUrl}/auth/v1/resend`;
      authPayload = {
        type: "signup",
        email,
      };
    } else {
      authEndpoint = `${supabaseUrl}/auth/v1/recover`;
      authPayload = { email };
    }

    const gotrueRes = await fetch(authEndpoint, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        apikey: supabaseAnonKey,
        Authorization: `Bearer ${supabaseAnonKey}`,
      },
      body: JSON.stringify(authPayload),
    });

    const rawText = await gotrueRes.text();
    let parsed: Record<string, unknown> = {};
    try {
      parsed = rawText ? JSON.parse(rawText) : {};
    } catch {
      parsed = {};
    }

    if (!gotrueRes.ok) {
      const rawErr = String(parsed.msg || parsed.error_description || parsed.error || rawText || `HTTP ${gotrueRes.status}`);
      const errCode = String(parsed.error_code || parsed.code || "");
      const mapped = mapFriendlyAuthError(gotrueRes.status, rawErr, errCode);

      await supabaseAdmin.rpc("finalize_otp_dispatch_log", {
        p_log_id: guard.log_id,
        p_status: gotrueRes.status === 429 ? "blocked_rate_limit" : "provider_failed",
        p_provider_message_id: null,
        p_error_detail: rawErr.slice(0, 250),
        p_failure_category: mapped.failureCategory,
        p_retry_count: 0,
      });

      return jsonResponse({
        success: false,
        reasonCode: gotrueRes.status === 429
          ? "PROVIDER_RATE_LIMIT"
          : mapped.failureCategory === "validation_error"
            ? "INVALID_PASSWORD"
            : "PROVIDER_DELIVERY_ERROR",
        retryAfterSeconds: mapped.retryAfterSeconds,
        logId: guard.log_id,
        error: mapped.userMessage,
      }, gotrueRes.status === 429 ? 429 : 400);
    }

    const userObj = (parsed.user as Record<string, unknown> | undefined) ?? (parsed.id ? parsed : null);
    const sessionObj = (parsed.access_token ? parsed : (parsed.session as Record<string, unknown> | null)) ?? null;
    const messageId = typeof parsed.message_id === "string" ? parsed.message_id : null;
    const isAlreadyRegisteredObfuscated =
      action === "signup" &&
      userObj !== null &&
      Array.isArray((userObj as Record<string, unknown>).identities) &&
      ((userObj as Record<string, unknown>).identities as unknown[]).length === 0;

    if (isAlreadyRegisteredObfuscated) {
      await supabaseAdmin.rpc("finalize_otp_dispatch_log", {
        p_log_id: guard.log_id,
        p_status: "provider_failed",
        p_provider_message_id: null,
        p_error_detail: "Email already registered (empty identities).",
        p_failure_category: "already_registered",
        p_retry_count: 0,
      });

      return jsonResponse({
        success: true,
        cooldownSeconds: 0,
        logId: guard.log_id,
        data: {
          user: userObj,
          session: sessionObj,
        },
      }, 200);
    }

    await supabaseAdmin.rpc("finalize_otp_dispatch_log", {
      p_log_id: guard.log_id,
      p_status: "allowed_dispatched",
      p_provider_message_id: messageId,
      p_error_detail: null,
      p_failure_category: null,
      p_retry_count: 0,
    });

    // IMPORTANT: GoTrue HTTP 200 only means Supabase Auth accepted the request and
    // attempted synchronous handoff to Gmail SMTP (smtp.gmail.com:587).
    // Final recipient inbox delivery is asynchronous and cannot be confirmed here.
    return jsonResponse({
      success: true,
      cooldownSeconds: Number(guard.cooldown_seconds || 60),
      logId: guard.log_id,
      deliveryState: {
        requestAccepted: true,
        authProviderAccepted: true,
        smtpHandoffAttempted: true,
        actualDeliveryConfirmed: false,
        bounceReceived: false,
        stage: "delivery_status_unknown",
        smtpProvider: "gmail_smtp",
        senderEmail: "earnflow.user@gmail.com",
        note: "Auth provider accepted request and attempted Gmail SMTP handoff; final inbox delivery status is unknown.",
      },
      data: {
        user: userObj,
        session: sessionObj,
      },
    }, 200);
  } catch (err) {
    console.error("auth-otp-gateway unexpected error:", err);
    return jsonResponse({
      success: false,
      error: "Unexpected error processing verification request.",
    }, 500);
  }
});
