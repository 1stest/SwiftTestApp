import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: cors });
  }

  const apiURL = Deno.env.get("EXTERNAL_API_URL");
  if (!apiURL) {
    return Response.json(
      { configured: false, items: [] },
      { headers: cors },
    );
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const cacheKey = "external-data";
  const { data: cached } = await supabase
    .from("external_cache")
    .select("payload, fetched_at")
    .eq("cache_key", cacheKey)
    .maybeSingle();

  const fetchedAt = cached?.fetched_at ? Date.parse(cached.fetched_at) : 0;
  if (cached?.payload && Date.now() - fetchedAt < 60 * 60 * 1000) {
    return Response.json(cached.payload, { headers: cors });
  }

  const upstream = await fetch(apiURL, {
    headers: { Authorization: `Bearer ${Deno.env.get("EXTERNAL_API_KEY") ?? ""}` },
  });
  if (!upstream.ok) {
    return Response.json(
      { configured: true, items: [], error: "The outside API did not respond." },
      { status: 502, headers: cors },
    );
  }

  const body = await upstream.json();
  const payload = {
    configured: true,
    items: Array.isArray(body?.items) ? body.items.map(String) : [],
  };
  await supabase.from("external_cache").upsert({
    cache_key: cacheKey,
    payload,
    fetched_at: new Date().toISOString(),
  });
  return Response.json(payload, { headers: cors });
});
