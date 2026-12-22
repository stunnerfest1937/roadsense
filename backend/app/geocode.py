"""Place search (geocoding) for the Routes screen.

Why the app does not call a geocoder directly any more:
- Nominatim matches whole words only ("VIT" -> a river in Bulgaria, "Hinjaw" -> nothing)
  and its usage policy forbids search-as-you-type. So suggestions come from Photon
  (https://photon.komoot.io), an OpenStreetMap search engine built for autocomplete.
- Nominatim is still used, but only when the user explicitly submits a search
  (presses the keyboard's search key) and Photon has nothing.
- One server-side cache + rate limiter covers every phone, so typing the same
  thing twice never hits the public services twice.

Configuration (environment variables, no API keys needed):
  PHOTON_URL, NOMINATIM_URL, GEOCODER_USER_AGENT, GEOCODER_COUNTRY (default "in")
"""
import math
import os
import threading
import time
from collections import OrderedDict

import httpx

PHOTON_URL = os.getenv("PHOTON_URL", "https://photon.komoot.io/api/")
PHOTON_REVERSE_URL = os.getenv("PHOTON_REVERSE_URL", "https://photon.komoot.io/reverse")
NOMINATIM_URL = os.getenv("NOMINATIM_URL", "https://nominatim.openstreetmap.org/search")
# Both services ask clients to identify themselves.
USER_AGENT = os.getenv("GEOCODER_USER_AGENT", "RoadSenseLite/0.2 (student road-condition project)")
COUNTRY = os.getenv("GEOCODER_COUNTRY", "in").lower()
INDIA_BBOX = "68.1,6.5,97.4,35.7"  # lon_min, lat_min, lon_max, lat_max

TIMEOUT_S = 8.0
CACHE_TTL_S = 24 * 3600
CACHE_SIZE = 1000
MIN_INTERVAL_S = {"photon": 0.3, "nominatim": 1.1}  # Nominatim policy: max 1 request/second
RATE_LIMIT_COOLDOWN_S = 30.0
DUPLICATE_RADIUS_M = 300.0


class GeocoderBusy(Exception):
    """The upstream service rate-limited us. Try again in a few seconds."""


class GeocoderUnavailable(Exception):
    """The upstream service could not be reached or returned an error."""


# ---------------------------------------------------------------- cache + limits

_cache: "OrderedDict[tuple, tuple[float, list]]" = OrderedDict()
_cache_lock = threading.Lock()
_provider_locks = {p: threading.Lock() for p in MIN_INTERVAL_S}
_last_call = {p: 0.0 for p in MIN_INTERVAL_S}
_cooldown_until = {p: 0.0 for p in MIN_INTERVAL_S}


def clear_cache():
    with _cache_lock:
        _cache.clear()
    for p in MIN_INTERVAL_S:
        _last_call[p] = 0.0
        _cooldown_until[p] = 0.0


def _cache_get(key):
    with _cache_lock:
        hit = _cache.get(key)
        if hit is None:
            return None
        stored_at, value = hit
        if time.time() - stored_at > CACHE_TTL_S:
            del _cache[key]
            return None
        _cache.move_to_end(key)
        return value


def _cache_put(key, value):
    with _cache_lock:
        _cache[key] = (time.time(), value)
        _cache.move_to_end(key)
        while len(_cache) > CACHE_SIZE:
            _cache.popitem(last=False)


def _http_get(provider, url, params):
    """GET with per-provider spacing and 429 back-off. Returns parsed JSON."""
    if time.time() < _cooldown_until[provider]:
        raise GeocoderBusy(provider)
    with _provider_locks[provider]:  # one request per provider at a time
        wait = _last_call[provider] + MIN_INTERVAL_S[provider] - time.time()
        if wait > 0:
            time.sleep(wait)
        try:
            r = httpx.get(url, params=params, headers={"User-Agent": USER_AGENT},
                          timeout=TIMEOUT_S)
        except httpx.HTTPError as e:
            raise GeocoderUnavailable(f"{provider}: {e.__class__.__name__}") from e
        finally:
            _last_call[provider] = time.time()
    if r.status_code == 429:
        _cooldown_until[provider] = time.time() + RATE_LIMIT_COOLDOWN_S
        raise GeocoderBusy(provider)
    if r.status_code != 200:
        raise GeocoderUnavailable(f"{provider}: HTTP {r.status_code}")
    try:
        return r.json()
    except ValueError as e:
        raise GeocoderUnavailable(f"{provider}: bad response") from e


# ---------------------------------------------------------------- providers

def _join(*parts):
    seen, out = set(), []
    for p in parts:
        if p and p.lower() not in seen:
            seen.add(p.lower())
            out.append(p)
    return ", ".join(out)


def _photon(q, lat, lon, limit):
    params = {"q": q, "limit": limit * 2, "lang": "en"}  # extra, as duplicates get merged
    if COUNTRY == "in":
        params["bbox"] = INDIA_BBOX
    if lat is not None and lon is not None:
        params["lat"], params["lon"] = lat, lon  # prefer places near the user
    data = _http_get("photon", PHOTON_URL, params)
    out = []
    for f in data.get("features", []):
        p = f.get("properties", {})
        if COUNTRY and (p.get("countrycode") or "").lower() not in ("", COUNTRY):
            continue
        name = p.get("name") or p.get("street")
        coords = (f.get("geometry") or {}).get("coordinates") or []
        if not name or len(coords) != 2:
            continue
        place_lon, place_lat = float(coords[0]), float(coords[1])
        street = _join(p.get("housenumber"), p.get("street"))
        address = _join(street, p.get("locality"), p.get("district"), p.get("city"),
                        p.get("county") if not p.get("city") else None, p.get("state"))
        out.append({
            "id": f"{p.get('osm_type', '')}{p.get('osm_id', '')}",
            "name": name,
            "address": address.replace(name + ", ", "", 1) if address.startswith(name + ",") else address,
            "lat": place_lat,
            "lon": place_lon,
            # OSM tags like building=yes carry no meaning in the value: show the key instead
            "kind": (p.get("osm_value") if p.get("osm_value") not in (None, "", "yes")
                     else p.get("osm_key") or "place").replace("_", " "),
            "source": "photon",
        })
    return out


def _nominatim(q, limit):
    params = {"q": q, "format": "jsonv2", "limit": limit, "addressdetails": 1}
    if COUNTRY:
        params["countrycodes"] = COUNTRY
    data = _http_get("nominatim", NOMINATIM_URL, params)
    out = []
    for d in data:
        display = d.get("display_name", "")
        name = d.get("name") or display.split(",")[0]
        address = display[len(name) + 2:] if display.startswith(name + ", ") else display
        out.append({
            "id": f"{(d.get('osm_type') or '')[:1].upper()}{d.get('osm_id', '')}",
            "name": name,
            "address": address,
            "lat": float(d["lat"]),
            "lon": float(d["lon"]),
            "kind": (d.get("type") or d.get("category") or "place").replace("_", " "),
            "source": "nominatim",
        })
    return out


# ---------------------------------------------------------------- public API

def _distance_m(a, b):
    dy = (a["lat"] - b["lat"]) * 111_320
    dx = (a["lon"] - b["lon"]) * 111_320 * math.cos(math.radians(a["lat"]))
    return math.hypot(dx, dy)


def dedupe(places):
    """Drop repeats of the same place: same name within a few hundred metres
    (OSM often has a station as a building, a platform and a stop)."""
    kept = []
    for p in places:
        if any(k["name"].lower() == p["name"].lower() and _distance_m(k, p) < DUPLICATE_RADIUS_M
               for k in kept):
            continue
        kept.append(p)
    return kept


# Kinds people usually mean when they search (shown first), and kinds that are
# rarely the intended destination (shown last). Everything else keeps its order.
IMPORTANT_KINDS = {"aerodrome", "airport", "station", "halt", "college", "university",
                   "city", "town", "village", "suburb", "quarter", "neighbourhood",
                   "locality", "hospital", "bus station", "administrative"}
MINOR_KINDS = {"building", "industrial", "house", "yes", "commercial", "farmland",
               "construction", "office", "stop", "platform"}


def rank(places, q):
    """Stable re-order: exact name match, then important places, then the rest."""
    wanted = q.split(",")[0].strip().lower()

    def bucket(p):
        if p["name"].lower() == wanted and p["kind"] not in MINOR_KINDS:
            return 0
        if p["kind"] in IMPORTANT_KINDS:
            return 1
        return 3 if p["kind"] in MINOR_KINDS else 2

    return sorted(places, key=bucket)


def normalize_query(q):
    return " ".join(q.split()).strip()


def search_places(q, lat=None, lon=None, limit=6, submit=False):
    """Returns (results, source). `submit=True` means the user pressed search,
    which allows a Nominatim fallback when the autocomplete source has nothing."""
    q = normalize_query(q)
    # bias only needs ~10 km precision; rounding also makes the cache effective
    blat = round(lat, 1) if lat is not None else None
    blon = round(lon, 1) if lon is not None else None
    key = (q.lower(), blat, blon, limit, submit)
    cached = _cache_get(key)
    if cached is not None:
        return cached

    photon_error = None
    try:
        results = rank(dedupe(_photon(q, blat, blon, limit)), q)[:limit]
        source = "photon"
    except (GeocoderBusy, GeocoderUnavailable) as e:
        results, source, photon_error = [], "photon", e

    if not results and submit:
        results = rank(dedupe(_nominatim(q, limit)), q)[:limit]
        source = "nominatim"
    elif photon_error is not None:
        raise photon_error

    _cache_put(key, (results, source))
    return results, source


def reverse_area(lat, lon):
    """Area name for a point, e.g. {"name": "Baner", "address": "Pune, Maharashtra"}.
    Only area-level names (suburb / locality / city), never a house or street, and the
    point is rounded to ~100 m first. Returns None when nothing is known there."""
    rlat, rlon = round(lat, 3), round(lon, 3)
    key = ("reverse", rlat, rlon)
    cached = _cache_get(key)
    if cached is not None:
        return cached[0]
    data = _http_get("photon", PHOTON_REVERSE_URL,
                     {"lat": rlat, "lon": rlon, "lang": "en", "limit": 1})
    result = None
    for f in data.get("features", []):
        p = f.get("properties", {})
        if p.get("type") in ("district", "locality", "city", "county") and p.get("name"):
            area = p["name"]  # the result IS an area (e.g. suburb "Baner")
        else:
            area = p.get("district") or p.get("locality") or p.get("city") or p.get("county")
        if not area:
            continue
        town = p.get("city") or p.get("county")
        region = _join(town if town != area else None, p.get("state"))
        result = {"name": area, "address": region}
        break
    _cache_put(key, (result, "photon"))
    return result
