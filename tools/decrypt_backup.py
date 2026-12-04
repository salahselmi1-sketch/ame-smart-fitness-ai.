#!/usr/bin/env python3
"""Owner recovery tool: decrypt an AME backup (.amebk) to JSON on a computer.
Format: b"AMEBK1" | salt(16) | nonce(12) | ciphertext | tag(16);
key = PBKDF2-HMAC-SHA256(password, salt, 60000, 32); AES-256-GCM.
Usage: python3 tools/decrypt_backup.py backup.amebk out.json"""
import getpass, hashlib, sys
from cryptography.hazmat.primitives.ciphers.aead import AESGCM


def decrypt(data: bytes, password: str) -> bytes:
    if data[:6] != b'AMEBK1':
        raise ValueError('not an AME backup')
    salt, nonce, rest = data[6:22], data[22:34], data[34:]
    key = hashlib.pbkdf2_hmac('sha256', password.encode(), salt, 60000, 32)
    return AESGCM(key).decrypt(nonce, rest, None)


def encrypt(clear: bytes, password: str, salt: bytes, nonce: bytes) -> bytes:
    key = hashlib.pbkdf2_hmac('sha256', password.encode(), salt, 60000, 32)
    return b'AMEBK1' + salt + nonce + AESGCM(key).encrypt(nonce, clear, None)


if __name__ == '__main__':
    src, dst = sys.argv[1], sys.argv[2]
    out = decrypt(open(src, 'rb').read(), getpass.getpass('Backup password: '))
    open(dst, 'wb').write(out)
    print('written', dst)
