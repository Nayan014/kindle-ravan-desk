/**
 * Fetches current conditions and today's forecast from Open-Meteo (free, no API key).
 */

const WEATHER_LABELS = {
  0: "Clear",
  1: "Mostly Clear",
  2: "Partly Cloudy",
  3: "Overcast",
  45: "Fog",
  48: "Rime Fog",
  51: "Light Drizzle",
  53: "Drizzle",
  55: "Dense Drizzle",
  61: "Light Rain",
  63: "Rain",
  65: "Heavy Rain",
  71: "Light Snow",
  73: "Snow",
  75: "Heavy Snow",
  80: "Rain Showers",
  81: "Showers",
  82: "Heavy Showers",
  95: "Thunderstorm",
};

export async function fetchWeather({ latitude, longitude, timeZone, cityName }) {
  const url = new URL("https://api.open-meteo.com/v1/forecast");
  url.searchParams.set("latitude", String(latitude));
  url.searchParams.set("longitude", String(longitude));
  url.searchParams.set("current", "temperature_2m,weather_code");
  url.searchParams.set("daily", "temperature_2m_max,temperature_2m_min,precipitation_probability_max");
  url.searchParams.set("timezone", timeZone);
  url.searchParams.set("forecast_days", "1");

  const res = await fetch(url.toString(), { headers: { "User-Agent": "kindle-desk-worker" } });
  if (!res.ok) {
    throw new Error(`Open-Meteo HTTP ${res.status}`);
  }
  const data = await res.json();
  const code = data?.current?.weather_code ?? 0;

  return {
    city: cityName || "",
    tempC: data?.current?.temperature_2m ?? null,
    minC: data?.daily?.temperature_2m_min?.[0] ?? null,
    maxC: data?.daily?.temperature_2m_max?.[0] ?? null,
    rainProb: data?.daily?.precipitation_probability_max?.[0] ?? null,
    condition: WEATHER_LABELS[code] || `Code ${code}`,
  };
}
