"""Place search: upstream services are faked, so these tests never touch the internet."""
import pytest
from fastapi.testclient import TestClient

from app import geocode as G


def photon_feature(name, lat, lon, osm_value="suburb", city="Pune", osm_id=1):
    return {
        "geometry": {"type": "Point", "coordinates": [lon, lat]},
        "properties": {"name": name, "osm_type": "N", "osm_id": osm_id, "osm_key": "place",
                       "osm_value": osm_value, "city": city, "state": "Maharashtra",
                       "countrycode": "IN"},
    }


@pytest.fixture()
def client(tmp_path, monkeypatch):
    monkeypatch.setattr("app.db.DB_PATH", str(tmp_path / "t.db"))
    G.clear_cache()
    from app.main import app
    return TestClient(app)


@pytest.fixture()
def upstream(monkeypatch):
    """Records upstream calls; tests set .photon / .nominatim to the fake responses."""
    class Fake:
        calls = []
        photon = {"features": []}
        nominatim = []

        def __call__(self, provider, url, params):
            self.calls.append((provider, params["q"]))
            value = getattr(self, provider)
            if isinstance(value, Exception):
                raise value
            return value

    fake = Fake()
    fake.calls = []
    monkeypatch.setattr(G, "_http_get", fake)
    return fake


def test_partial_name_returns_named_suggestions_with_coordinates(client, upstream):
    upstream.photon = {"features": [
        photon_feature("Vishwakarma Institute of Technology (VIT)", 18.4636, 73.8682, "college", osm_id=7),
    ]}
    body = client.get("/places", params={"q": "VIT", "lat": 18.52, "lon": 73.85}).json()
    top = body["results"][0]
    assert top["name"].startswith("Vishwakarma Institute")
    assert "Pune" in top["address"] and top["kind"] == "college"
    assert top["lat"] == pytest.approx(18.4636) and top["lon"] == pytest.approx(73.8682)
    assert body["source"] == "photon"


def test_duplicate_osm_objects_are_merged(client, upstream):
    upstream.photon = {"features": [
        photon_feature("Pune Railway Station", 18.5289, 73.8744, "station", osm_id=1),
        photon_feature("Pune Railway Station", 18.5291, 73.8740, "railway", osm_id=2),  # same place
        photon_feature("Pune Railway Station MSRTC Bus Stand", 18.5296, 73.8749, "yes", osm_id=3),
    ]}
    names = [p["name"] for p in client.get("/places", params={"q": "Pune Rail"}).json()["results"]]
    assert names == ["Pune Railway Station", "Pune Railway Station MSRTC Bus Stand"]


def test_same_query_is_served_from_cache(client, upstream):
    upstream.photon = {"features": [photon_feature("Baner", 18.559, 73.785)]}
    client.get("/places", params={"q": "Baner, Pune"})
    client.get("/places", params={"q": "  baner,   pune "})  # same after normalising
    assert len(upstream.calls) == 1


def test_typing_never_uses_nominatim(client, upstream):
    body = client.get("/places", params={"q": "xqzzplk"}).json()
    assert body["results"] == []
    assert [c[0] for c in upstream.calls] == ["photon"]


def test_submitted_search_falls_back_to_nominatim(client, upstream):
    upstream.nominatim = [{"name": "Chhatrapati Shivaji Maharaj International Airport",
                           "display_name": "Chhatrapati Shivaji Maharaj International Airport, Mumbai, Maharashtra, India",
                           "lat": "19.0896", "lon": "72.8656", "type": "aerodrome",
                           "osm_type": "way", "osm_id": 9}]
    body = client.get("/places", params={"q": "Mumbai Airport", "submit": "true"}).json()
    assert body["source"] == "nominatim"
    assert body["results"][0]["address"] == "Mumbai, Maharashtra, India"
    assert [c[0] for c in upstream.calls] == ["photon", "nominatim"]


def test_upstream_down_gives_503_and_rate_limit_gives_429(client, upstream):
    upstream.photon = G.GeocoderUnavailable("photon: ConnectError")
    assert client.get("/places", params={"q": "Hinjawadi"}).status_code == 503
    upstream.photon = G.GeocoderBusy("photon")
    assert client.get("/places", params={"q": "Hinjewadi"}).status_code == 429


def test_query_validation(client, upstream):
    assert client.get("/places", params={"q": "a"}).status_code == 422
    assert client.get("/places", params={"q": "  "}).status_code == 422
    assert upstream.calls == []


def test_places_outside_india_are_dropped(client, upstream):
    foreign = photon_feature("Vit", 43.4, 24.6)
    foreign["properties"]["countrycode"] = "BG"
    upstream.photon = {"features": [foreign, photon_feature("Vitthalwadi", 18.49, 73.83)]}
    names = [p["name"] for p in client.get("/places", params={"q": "Vit"}).json()["results"]]
    assert names == ["Vitthalwadi"]


def test_ranking_prefers_the_place_people_mean(client, upstream):
    upstream.photon = {"features": [
        photon_feature("Mumbai Airport Bus Depot", 19.093, 72.858, "industrial", "Mumbai", osm_id=1),
        photon_feature("Chhatrapati Shivaji Maharaj International Airport", 19.090, 72.864,
                       "aerodrome", "Mumbai", osm_id=2),
        photon_feature("Airport Road", 19.10, 72.87, "primary", "Mumbai", osm_id=3),
    ]}
    names = [p["name"] for p in client.get("/places", params={"q": "Mumbai Airport"}).json()["results"]]
    assert names[0].startswith("Chhatrapati Shivaji") and names[-1] == "Mumbai Airport Bus Depot"

    G.clear_cache()
    upstream.photon = {"features": [
        photon_feature("Pune Railway Station MSRTC Bus Stand", 18.5296, 73.8749, "yes", osm_id=4),
        photon_feature("Pune Railway Station", 18.5289, 73.8744, "station", osm_id=5),
    ]}
    names = [p["name"] for p in client.get("/places", params={"q": "Pune Railway Station"}).json()["results"]]
    assert names[0] == "Pune Railway Station"


def test_reverse_gives_area_names_only(client, monkeypatch):
    calls = []

    def fake(provider, url, params):
        calls.append(params)
        return {"features": [{"properties": {"name": "Some House 12", "type": "house",
                                             "street": "Baner Road", "district": "Baner",
                                             "city": "Pune", "state": "Maharashtra"}}]}

    monkeypatch.setattr(G, "_http_get", fake)
    body = client.get("/reverse", params={"lat": 18.559123, "lon": 73.785456}).json()
    assert body == {"name": "Baner", "address": "Pune, Maharashtra"}
    assert calls[0]["lat"] == 18.559 and calls[0]["lon"] == 73.785  # rounded to ~100 m
    client.get("/reverse", params={"lat": 18.5591, "lon": 73.7854})  # same area: cached
    assert len(calls) == 1


def test_reverse_nothing_known_is_404(client, monkeypatch):
    monkeypatch.setattr(G, "_http_get", lambda *a: {"features": []})
    assert client.get("/reverse", params={"lat": 10.0, "lon": 80.0}).status_code == 404


def test_reverse_area_result_uses_its_own_name(client, monkeypatch):
    monkeypatch.setattr(G, "_http_get", lambda *a: {"features": [{"properties": {
        "name": "Hinjawadi", "type": "district", "county": "Mulshi Subdistrict", "state": "Maharashtra"}}]})
    body = client.get("/reverse", params={"lat": 18.593, "lon": 73.738}).json()
    assert body == {"name": "Hinjawadi", "address": "Mulshi Subdistrict, Maharashtra"}
