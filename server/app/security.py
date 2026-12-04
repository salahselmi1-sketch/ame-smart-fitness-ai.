"""Password hashing (format-compatible with the app's Pbkdf2 class) and JWT."""
import base64, hashlib, hmac, os, time
import jwt

ITERATIONS = 60000


def hash_secret(secret: str, salt: bytes | None = None, iterations: int = ITERATIONS) -> str:
    salt = salt or os.urandom(16)
    dk = hashlib.pbkdf2_hmac('sha256', secret.encode(), salt, iterations, 32)
    return f"pbkdf2_sha256${iterations}${base64.b64encode(salt).decode()}${base64.b64encode(dk).decode()}"


def verify_secret(secret: str, stored: str) -> bool:
    try:
        algo, it, salt, dk = stored.split('$')
        if algo != 'pbkdf2_sha256':
            return False
        exp = base64.b64decode(dk)
        got = hashlib.pbkdf2_hmac('sha256', secret.encode(), base64.b64decode(salt), int(it), len(exp))
        return hmac.compare_digest(got, exp)
    except (ValueError, TypeError):
        return False


def issue_token(secret: str, user_id: int, role: str, ttl_s: int = 12 * 3600) -> str:
    now = int(time.time())
    return jwt.encode({'sub': str(user_id), 'role': role, 'iat': now, 'exp': now + ttl_s}, secret, algorithm='HS256')


def read_token(secret: str, token: str) -> dict:
    return jwt.decode(token, secret, algorithms=['HS256'])
