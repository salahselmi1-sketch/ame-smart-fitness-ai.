"""End-to-end API tests (need fastapi, sqlalchemy, httpx: pip install -r requirements.txt)."""
import os, pathlib, sys, importlib
import pytest
pytest.importorskip('fastapi'); pytest.importorskip('sqlalchemy'); pytest.importorskip('httpx')
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))


@pytest.fixture()
def client(tmp_path, monkeypatch):
    monkeypatch.setenv('JWT_SECRET', 's' * 48)
    monkeypatch.setenv('DATABASE_URL', f'sqlite:///{tmp_path}/t.db')
    monkeypatch.setenv('OWNER_USERNAME', 'owner'); monkeypatch.setenv('OWNER_PASSWORD', 'owner-pass-123')
    monkeypatch.setenv('AI_PROVIDER', 'none')
    import app.main as m; importlib.reload(m)
    from fastapi.testclient import TestClient
    with TestClient(m.app) as c:
        yield c


def tok(c, u, p):
    r = c.post('/auth/login', json={'username': u, 'password': p}); assert r.status_code == 200, r.text
    return {'authorization': 'Bearer ' + r.json()['access_token']}


def test_flow(client):
    assert client.get('/health').json()['status'] == 'ok'
    assert client.post('/auth/login', json={'username': 'owner', 'password': 'nope'}).status_code == 401
    h = tok(client, 'owner', 'owner-pass-123')
    assert client.post('/users', headers=h, json={'username': 'coach1', 'password': 'coach-pass-1', 'role': 'coach'}).status_code == 200
    assert client.post('/users', headers=h, json={'username': 'user1', 'password': 'user-pass-12', 'role': 'user'}).status_code == 200
    hc, hu = tok(client, 'coach1', 'coach-pass-1'), tok(client, 'user1', 'user-pass-12')
    assert client.get('/users', headers=hc).status_code == 403
    assert client.post('/sync/push', headers=hu, json={'records': [{'id': 1, 'kind': 'weight', 'ts': '2026-01-01', 'data': '{"kg": 80}'}]}).json()['stored'] == 1
    users = {u['username']: u['id'] for u in client.get('/users', headers=h).json()}
    assert client.get(f"/sync/pull?client_id={users['user1']}&scope=training", headers=hc).status_code == 403
    gid = client.post('/consents', headers=hu, json={'grantee_id': users['coach1'], 'scope': 'training'}).json()['id']
    r = client.get(f"/sync/pull?client_id={users['user1']}&scope=training", headers=hc)
    assert r.status_code == 200 and r.json()[0]['data'] == {'kg': 80}
    client.delete(f'/consents/{gid}', headers=hu)
    assert client.get(f"/sync/pull?client_id={users['user1']}&scope=training", headers=hc).status_code == 403
    # AI: disabled until the owner enables the capability; forbidden ones are stripped
    assert client.post('/ai/advise', headers=hu, json={'capability': 'explain_recommendation', 'question': 'x'}).status_code == 403
    pol = client.put('/ai/policy', headers=h, json={'enabled': ['explain_recommendation', 'edit_rules']}).json()
    assert pol['enabled'] == ['explain_recommendation']
    assert client.post('/ai/advise', headers=hu, json={'capability': 'explain_recommendation', 'question': 'x'}).status_code == 503
    assert 'emergency' in client.post('/ai/advise', headers=hu, json={'capability': 'explain_recommendation', 'question': 'I have chest pain'}).json()['answer']
    assert client.put('/content', headers=hc, json={'entity': 'rule', 'entity_id': 'r', 'data': {}}).status_code == 403
    assert client.get('/audit', headers=h).status_code == 200
