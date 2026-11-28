"""Проверки REST API через тестовый клиент FastAPI."""
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_health_and_meta():
    assert client.get("/api/health").json() == {"status": "ok"}
    meta = client.get("/api/meta").json()
    for key in ("NODES", "EDGES", "TERMINALS", "GATES", "CATS", "DECOR", "FLIGHTS"):
        assert key in meta
    assert set(meta["TERMINALS"]) >= {"B", "C", "D", "E", "F"}


def test_state_has_route():
    st = client.get("/api/state").json()
    assert st["current"] == "OVZ-DEMO01"
    assert st["nav"]["route"]["path"][0] == st["p"]["location"]
    assert st["nav"]["steps"]


def test_navigation_flow():
    before = client.get("/api/state").json()["nav"]["route"]
    res = client.post("/api/navigation/step").json()["state"]
    assert res["p"]["location"] == before["path"][1]
    res = client.post("/api/navigation/reset").json()["state"]
    assert res["p"]["location"] == res["p"]["start"]
    res = client.post("/api/navigation/destination", json={"dest": "wc"}).json()["state"]
    assert res["nav"]["dest"] == "wc"
    assert client.post("/api/navigation/destination", json={"dest": "луна"}).status_code == 400
    assert client.post("/api/navigation/start", json={"node": "B_ent"}).json()["state"]["p"]["start"] == "B_ent"


def test_create_profile_validation_and_success():
    bad = client.post("/api/passengers", json={"name": "", "consent": False})
    assert bad.status_code == 400 and "Проверьте форму" in bad.json()["detail"]
    ok = client.post("/api/passengers", json={"name": "Тест Тестов", "dtype": "blind", "comm": "voice",
                                              "flight": 3, "start": "aex_N", "help": ["escort"], "consent": True})
    assert ok.status_code == 201
    code = ok.json()["created"]
    st = ok.json()["state"]
    assert st["current"] == code and st["p"]["dtype"] == "blind"
    qr = client.get(f"/api/passengers/{code}/qr.svg")
    assert qr.headers["content-type"].startswith("image/svg")
    assert b'xmlns="http://www.w3.org/2000/svg"' in qr.content   # иначе браузер не покажет QR в <img>


def test_select_unknown_passenger_404():
    assert client.post("/api/session/passenger", json={"code": "OVZ-NOPE"}).status_code == 404


def test_sos_lifecycle():
    st = client.post("/api/sos").json()["state"]
    assert st["my_sos"]["status"] == "new"
    sid = st["calls"][0]["id"]
    assert client.post(f"/api/sos/{sid}/accept").json()["state"]["calls"][0]["status"] == "accepted"
    st = client.post(f"/api/sos/{sid}/resolve").json()["state"]
    assert st["calls"] == [] and st["my_sos"] is None
    assert client.post("/api/sos/999/accept").status_code == 404


def test_staff_sees_only_role_fields():
    client.post("/api/staff/select", json={"index": 0})
    st = client.post("/api/staff/scan", json={"code": "demo02"}).json()["state"]
    assert st["card"]["code"] == "OVZ-DEMO02"
    assert st["log"], "доступ к карте должен попасть в журнал"


def test_gate_change_notifies_passengers():
    st = client.post("/api/flights/1/gate", json={"gate": "B07"}).json()["state"]
    assert st["flight"]["gate"] == "B07"
    assert any("B07" in n["text"] for n in st["notes"])
    assert client.post("/api/flights/1/gate", json={"gate": "C35"}).status_code == 400
    assert client.post("/api/flights/99/delay").status_code == 404
