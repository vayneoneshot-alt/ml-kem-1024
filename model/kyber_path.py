"""Vi tri kyber-py (nam ngoai repo). Dat bien moi truong KYBER_PY neu de cho khac."""
import os
import sys

_DEFAULT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "golden_model", "kyber-py")
KYBER_PY = os.path.abspath(os.environ.get("KYBER_PY", _DEFAULT))
ASSETS = os.path.join(KYBER_PY, "assets")
SRC = os.path.join(KYBER_PY, "src")

if not os.path.isdir(ASSETS):
    sys.exit(f"Khong tim thay kyber-py tai {KYBER_PY}; dat bien moi truong KYBER_PY.")
