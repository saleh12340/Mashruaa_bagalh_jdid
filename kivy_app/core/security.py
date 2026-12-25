import hashlib
import hmac
import os

ITERATIONS = 120_000
SALT_BYTES = 16


def hash_secret(plain_text: str) -> str:
    """Hash a PIN or password with PBKDF2-HMAC-SHA256 and a random salt."""
    if not plain_text or not plain_text.strip():
        raise ValueError("الرمز السري لا يمكن أن يكون فارغاً")
    salt = os.urandom(SALT_BYTES)
    digest = hashlib.pbkdf2_hmac("sha256", plain_text.encode("utf-8"), salt, ITERATIONS)
    return f"pbkdf2_sha256${ITERATIONS}${salt.hex()}${digest.hex()}"


def verify_secret(plain_text: str, stored_hash: str) -> bool:
    """Constant-time verification against a stored PBKDF2-HMAC-SHA256 hash."""
    if not plain_text or not stored_hash:
        return False
    parts = stored_hash.split("$")
    if len(parts) != 4 or parts[0] != "pbkdf2_sha256":
        return False
    try:
        iterations = int(parts[1])
        salt = bytes.fromhex(parts[2])
        expected = bytes.fromhex(parts[3])
    except ValueError:
        return False
    actual = hashlib.pbkdf2_hmac("sha256", plain_text.encode("utf-8"), salt, iterations)
    return hmac.compare_digest(actual, expected)
