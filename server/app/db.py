"""Database tables (SQLAlchemy Core). PostgreSQL in production; SQLite works for local tests."""
from sqlalchemy import (JSON, Boolean, Column, DateTime, Integer, MetaData, String, Table, Text, create_engine, func)

meta = MetaData()
users = Table('users', meta,
              Column('id', Integer, primary_key=True), Column('username', String(80), unique=True, nullable=False),
              Column('role', String(40), nullable=False), Column('secret_hash', Text, nullable=False),
              Column('active', Boolean, default=True), Column('created_at', DateTime, server_default=func.now()))
records = Table('records', meta,
                Column('id', Integer, primary_key=True), Column('user_id', Integer, index=True, nullable=False),
                Column('device_record_id', Integer), Column('kind', String(40), index=True), Column('ts', String(40)),
                Column('data', JSON), Column('source', String(40)), Column('received_at', DateTime, server_default=func.now()))
grants = Table('grants', meta,
               Column('id', Integer, primary_key=True), Column('client_id', Integer, index=True),
               Column('grantee_id', Integer, index=True), Column('scope', String(20)), Column('revoked', Boolean, default=False))
content = Table('content', meta,
                Column('id', Integer, primary_key=True), Column('entity', String(40), index=True),
                Column('entity_id', String(120), index=True), Column('version', Integer), Column('data', JSON),
                Column('status', String(20)), Column('actor', String(120)), Column('reason', Text),
                Column('ts', DateTime, server_default=func.now()))
audit = Table('audit', meta,
              Column('id', Integer, primary_key=True), Column('ts', DateTime, server_default=func.now()),
              Column('actor', String(120)), Column('action', String(80)), Column('entity', String(200)), Column('detail', Text))
settings = Table('settings', meta, Column('key', String(80), primary_key=True), Column('value', JSON))


def make_engine(url: str):
    eng = create_engine(url, pool_pre_ping=True)
    meta.create_all(eng)
    return eng
