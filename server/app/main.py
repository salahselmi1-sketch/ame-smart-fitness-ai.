"""AME Smart Fitness AI — optional central server (FastAPI).
The mobile app is offline-first and fully usable without this server.
Run:  uvicorn app.main:app --host 0.0.0.0 --port 8000   (behind HTTPS)."""
import json, os
from typing import Any
import httpx
from fastapi import Depends, FastAPI, Header, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func, insert, select, update
from . import ai_policy, rbac, security
from .db import audit, content, grants, make_engine, records, settings, users

JWT_SECRET = os.environ.get('JWT_SECRET', '')
if len(JWT_SECRET) < 32:
    raise RuntimeError('JWT_SECRET must be set (>= 32 chars)')
engine = make_engine(os.environ.get('DATABASE_URL', 'sqlite:///./ame.db'))
app = FastAPI(title='AME Smart Fitness AI API', version='1.0.0')


def _log(actor: str, action: str, entity: str = '', detail: Any = None):
    with engine.begin() as c:
        c.execute(insert(audit).values(actor=actor, action=action, entity=entity,
                                       detail=None if detail is None else json.dumps(detail, ensure_ascii=False)[:4000]))


@app.on_event('startup')
def bootstrap_owner():
    u, p = os.environ.get('OWNER_USERNAME'), os.environ.get('OWNER_PASSWORD')
    with engine.begin() as c:
        has_owner = c.execute(select(func.count()).select_from(users).where(users.c.role == 'superAdmin')).scalar()
        if not has_owner and u and p and len(p) >= 10:
            c.execute(insert(users).values(username=u, role='superAdmin', secret_hash=security.hash_secret(p)))


class Principal(BaseModel):
    id: int
    role: str


def principal(authorization: str = Header(default='')) -> Principal:
    if not authorization.startswith('Bearer '):
        raise HTTPException(401, 'missing token')
    try:
        claims = security.read_token(JWT_SECRET, authorization[7:])
    except Exception:
        raise HTTPException(401, 'invalid token')
    with engine.connect() as c:
        row = c.execute(select(users).where(users.c.id == int(claims['sub']))).mappings().first()
    if not row or not row['active']:
        raise HTTPException(401, 'inactive')
    return Principal(id=row['id'], role=row['role'])  # role from DB, not from the token


def need(perm: str):
    def dep(p: Principal = Depends(principal)) -> Principal:
        if not rbac.can(p.role, perm):
            raise HTTPException(403, f'missing permission {perm}')
        return p
    return dep


@app.get('/health')
def health():
    return {'status': 'ok', 'version': '1.0.0'}


class Login(BaseModel):
    username: str
    password: str


@app.post('/auth/login')
def login(body: Login):
    with engine.connect() as c:
        row = c.execute(select(users).where(users.c.username == body.username)).mappings().first()
    if not row or not row['active'] or not security.verify_secret(body.password, row['secret_hash']):
        _log(body.username, 'login_failed')
        raise HTTPException(401, 'bad credentials')
    _log(f"{row['id']}", 'login')
    return {'access_token': security.issue_token(JWT_SECRET, row['id'], row['role']), 'role': row['role']}


class NewUser(BaseModel):
    username: str = Field(min_length=3, max_length=80)
    password: str = Field(min_length=10)
    role: str


@app.post('/users')
def create_user(body: NewUser, p: Principal = Depends(need('manage_users'))):
    if body.role not in rbac.ROLES or not rbac.can_assign_role(p.role, body.role):
        raise HTTPException(403, 'role not assignable')
    with engine.begin() as c:
        uid = c.execute(insert(users).values(username=body.username, role=body.role,
                                             secret_hash=security.hash_secret(body.password))).inserted_primary_key[0]
    _log(f'{p.id}', 'user_created', f'users/{uid}', {'role': body.role})
    return {'id': uid}


@app.get('/users')
def list_users(p: Principal = Depends(need('manage_users'))):
    with engine.connect() as c:
        return [dict(id=r['id'], username=r['username'], role=r['role'], active=r['active'])
                for r in c.execute(select(users)).mappings()]


class Push(BaseModel):
    records: list[dict]


@app.post('/sync/push')
def sync_push(body: Push, p: Principal = Depends(need('use_app'))):
    rows = []
    for r in body.records[:1000]:
        data = r.get('data')
        if isinstance(data, str):
            try:
                data = json.loads(data)
            except ValueError:
                data = {'raw': data}
        rows.append(dict(user_id=p.id, device_record_id=r.get('id'), kind=str(r.get('kind', ''))[:40],
                         ts=str(r.get('ts', ''))[:40], data=data, source=str(r.get('source', ''))[:40]))
    if rows:
        with engine.begin() as c:
            c.execute(insert(records), rows)
    _log(f'{p.id}', 'sync_push', 'records', {'n': len(rows)})
    return {'stored': len(rows)}


@app.get('/sync/pull')
def sync_pull(since_id: int = 0, client_id: int | None = None, scope: str = 'all', p: Principal = Depends(principal)):
    target = client_id or p.id
    with engine.connect() as c:
        g = [dict(r) for r in c.execute(select(grants)).mappings()]
        if not rbac.can_access_client(p.role, p.id, target, scope, g):
            raise HTTPException(403, 'no consent')
        rows = c.execute(select(records).where(records.c.user_id == target, records.c.id > since_id)
                         .order_by(records.c.id).limit(1000)).mappings().all()
    if target != p.id:
        _log(f'{p.id}', 'client_data_read', f'users/{target}', {'scope': scope})
    return [dict(r, received_at=str(r['received_at'])) for r in rows]


class Grant(BaseModel):
    grantee_id: int
    scope: str = Field(pattern='^(training|nutrition|rehab|all)$')


@app.post('/consents')
def grant(body: Grant, p: Principal = Depends(principal)):
    with engine.begin() as c:
        gid = c.execute(insert(grants).values(client_id=p.id, grantee_id=body.grantee_id, scope=body.scope)).inserted_primary_key[0]
    _log(f'{p.id}', 'consent_granted', f'grants/{gid}')
    return {'id': gid}


@app.delete('/consents/{gid}')
def revoke(gid: int, p: Principal = Depends(principal)):
    with engine.begin() as c:
        n = c.execute(update(grants).where(grants.c.id == gid, grants.c.client_id == p.id).values(revoked=True)).rowcount
    if not n:
        raise HTTPException(404)
    _log(f'{p.id}', 'consent_revoked', f'grants/{gid}')
    return {'ok': True}


class ContentPut(BaseModel):
    entity: str = Field(pattern='^(exercise|food|rule|protocol|pose_rules)$')
    entity_id: str
    data: dict
    reason: str = ''


PERM_FOR = {'exercise': 'edit_exercises', 'food': 'edit_foods', 'rule': 'edit_rules', 'protocol': 'edit_sport_protocols',
            'pose_rules': 'edit_rules'}


@app.put('/content')
def put_content(body: ContentPut, p: Principal = Depends(principal)):
    if not rbac.can(p.role, PERM_FOR[body.entity]):
        raise HTTPException(403)
    status = 'approved' if rbac.can(p.role, 'approve_content') else 'pending'
    with engine.begin() as c:
        v = (c.execute(select(func.max(content.c.version)).where(content.c.entity == body.entity,
                                                                content.c.entity_id == body.entity_id)).scalar() or 0) + 1
        c.execute(insert(content).values(entity=body.entity, entity_id=body.entity_id, version=v, data=body.data,
                                         status=status, actor=str(p.id), reason=body.reason))
    _log(f'{p.id}', 'content_put', f'{body.entity}/{body.entity_id}', {'version': v, 'status': status})
    return {'version': v, 'status': status}


@app.get('/content/{entity}')
def get_content(entity: str, p: Principal = Depends(principal)):
    with engine.connect() as c:
        rows = c.execute(select(content).where(content.c.entity == entity).order_by(content.c.entity_id, content.c.version)).mappings().all()
    latest = {}
    for r in rows:
        latest[r['entity_id']] = dict(r, ts=str(r['ts']))
    return list(latest.values())


@app.get('/audit')
def get_audit(limit: int = 300, p: Principal = Depends(need('view_audit'))):
    with engine.connect() as c:
        return [dict(r, ts=str(r['ts'])) for r in c.execute(select(audit).order_by(audit.c.id.desc()).limit(min(limit, 2000))).mappings()]


@app.put('/ai/policy')
def set_policy(policy: dict, p: Principal = Depends(need('edit_ai_policy'))):
    clean = {'enabled': sorted(set(policy.get('enabled', [])) & ai_policy.MAX_CAPABILITIES),
             'system_instructions': str(policy.get('system_instructions', ''))[:8000]}
    with engine.begin() as c:
        c.execute(settings.delete().where(settings.c.key == 'ai_policy'))
        c.execute(insert(settings).values(key='ai_policy', value=clean))
    _log(f'{p.id}', 'ai_policy_update', 'ai_policy', clean)
    return clean


class Ask(BaseModel):
    capability: str
    question: str = Field(max_length=4000)
    context: dict = {}


@app.post('/ai/advise')
def advise(body: Ask, p: Principal = Depends(need('use_app'))):
    with engine.connect() as c:
        row = c.execute(select(settings.c.value).where(settings.c.key == 'ai_policy')).first()
    policy = row[0] if row else {'enabled': []}
    if not ai_policy.allowed(policy, body.capability):
        raise HTTPException(403, 'capability disabled by owner policy')
    urgent = ai_policy.emergency_override(body.question)
    if urgent:
        return {'answer': urgent, 'source': 'safety_rule'}
    provider = os.environ.get('AI_PROVIDER', 'none')
    key = os.environ.get('AI_API_KEY', '')
    if provider == 'none' or not key:
        raise HTTPException(503, 'no AI provider configured')
    system = ai_policy.compose_system(policy)
    user = f"{body.question}\n\nDATA (JSON):\n{json.dumps(body.context, ensure_ascii=False)[:20000]}"
    model = os.environ.get('AI_MODEL', '')
    try:
        if provider == 'anthropic':
            r = httpx.post('https://api.anthropic.com/v1/messages', timeout=60,
                           headers={'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json'},
                           json={'model': model, 'max_tokens': 800, 'system': system, 'messages': [{'role': 'user', 'content': user}]})
            r.raise_for_status()
            answer = ''.join(b.get('text', '') for b in r.json().get('content', []))
        else:
            base = os.environ.get('AI_BASE_URL', '').rstrip('/')
            r = httpx.post(f'{base}/chat/completions', timeout=60, headers={'authorization': f'Bearer {key}'},
                           json={'model': model, 'messages': [{'role': 'system', 'content': system}, {'role': 'user', 'content': user}]})
            r.raise_for_status()
            answer = r.json()['choices'][0]['message']['content']
    except httpx.HTTPError as e:
        raise HTTPException(502, f'provider error: {type(e).__name__}')
    _log(f'{p.id}', 'ai_advise', body.capability)
    return {'answer': answer, 'source': provider}
