-- Configuration template for Kindle Desk.
-- Replace `worker_url` and `api_token` with your own Cloudflare Worker values before copying to your Kindle.
return {
    worker_url = "https://kindle-desk-worker.YOUR-SUBDOMAIN.workers.dev",
    api_token = "REPLACE_WITH_YOUR_SECRET_API_TOKEN",
    sync_times = { "05:00", "12:30" },
    auto_manage_wifi = false,
    default_landscape = true,
    keep_screen_awake = false,
}
